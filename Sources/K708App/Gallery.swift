import CryptoKit
import Foundation
import K708Core

/// Una imagen guardada con el encuadre y el fondo con los que se usó.
struct GalleryItem: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let file: String
    let fit: ScreenImage.Fit
    let background: String?
    var date: Date

    var thumbnail: String { "\(id)-mini.png" }

    /// Un JSON alterado no debe apuntar fuera de la galería: `remove` borra estos archivos.
    var isSafe: Bool {
        !id.isEmpty && id.allSatisfy(\.isHexDigit) && file.hasPrefix("\(id).") && !file.contains("/")
    }
}

/// Copias propias de cada imagen. Cada elemento tiene su JSON: uno dañado no afecta a los demás.
struct Gallery {
    let folder: URL
    private(set) var items: [GalleryItem] = []

    init(folder: URL) {
        self.folder = folder
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        items = files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(GalleryItem.self, from: Data(contentsOf: $0)) }
            .filter { $0.isSafe && FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.file).path) }
            .sorted { $0.date > $1.date }
    }

    func url(of item: GalleryItem) -> URL { folder.appendingPathComponent(item.file) }
    func thumbnailURL(of item: GalleryItem) -> URL { folder.appendingPathComponent(item.thumbnail) }

    /// Guarda la imagen o, si ya estaba con las mismas opciones, la pasa al principio.
    mutating func save(_ source: URL, name: String, fit: ScreenImage.Fit, background: String?,
                       thumbnail: ScreenImage, date: Date = Date()) throws {
        let data = try Data(contentsOf: source)
        var hash = SHA256()
        hash.update(data: data)
        hash.update(data: Data("|\(fit.rawValue)|\(background ?? "")".utf8))
        let id = K708Core.hex(hash.finalize().prefix(12)).replacingOccurrences(of: " ", with: "")

        let item: GalleryItem
        if var existing = items.first(where: { $0.id == id }) {
            existing.date = date
            item = existing
        } else {
            let ext = source.pathExtension.isEmpty ? "img" : source.pathExtension.lowercased()
            item = GalleryItem(id: id, name: name, file: "\(id).\(ext)", fit: fit, background: background, date: date)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url(of: item), options: .atomic)
            try thumbnail.writePNG(to: thumbnailURL(of: item))
        }
        try JSONEncoder().encode(item).write(to: folder.appendingPathComponent("\(id).json"), options: .atomic)
        items.removeAll { $0.id == id }
        items.insert(item, at: 0)
    }

    /// Borra solo las copias de la galería, nunca el archivo original.
    mutating func remove(_ item: GalleryItem) throws {
        try FileManager.default.removeItem(at: folder.appendingPathComponent("\(item.id).json"))
        try? FileManager.default.removeItem(at: url(of: item))
        try? FileManager.default.removeItem(at: thumbnailURL(of: item))
        items.removeAll { $0.id == item.id }
    }
}
