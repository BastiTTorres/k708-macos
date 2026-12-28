import AppKit
import K708Core
import K708HID
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    enum Keyboard: Equatable {
        case checking, disconnected, needsPermission
        case ready(battery: Int)
        case failed(String)
    }

    enum Upload: Equatable {
        case idle
        case running(done: Int, total: Int)
        case finished(note: String?)
        case failed(String)
    }

    struct Preview {
        let animation: ScreenAnimation
        let images: [CGImage]
    }

    @Published var keyboard = Keyboard.checking
    @Published var upload = Upload.idle
    @Published private(set) var fileURL: URL?
    @Published var preview: Preview?
    @Published var loadError: String?
    @Published private(set) var gallery: Gallery
    @Published var galleryError: String?
    @Published var fit = ScreenImage.Fit.cover { didSet { reload() } }
    /// nil: automático (el color de la esquina con recorte, negro en los demás casos).
    @Published var background: Color? { didSet { reload() } }

    var isUploading: Bool { if case .running = upload { return true } else { return false } }

    var canUpload: Bool {
        guard case .ready = keyboard, preview != nil else { return false }
        return !isUploading
    }

    /// Medido en el teclado: entre 2,5 y 3 s por frame.
    var estimatedSeconds: Int { (preview?.animation.frames.count ?? 0) * 27 / 10 + 1 }

    // KeyboardLink usa el run loop del hilo que lo crea: cada operación lo crea, usa y libera dentro de un bloque.
    private let keyboardQueue = DispatchQueue(label: "k708.keyboard", qos: .userInitiated)
    private var loadTask: Task<Void, Never>?
    private var name = ""
    private var applyingItem = false
    /// Evita que el Mac se duerma durante la subida.
    private var activity: NSObjectProtocol?

    nonisolated static let supportFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("K708", isDirectory: true)

    init(galleryFolder: URL = supportFolder.appendingPathComponent("Galeria", isDirectory: true)) {
        gallery = Gallery(folder: galleryFolder)
    }

    // MARK: Teclado

    func refresh() {
        guard !isUploading else { return }
        guard KeyboardLink.isConnected else { keyboard = .disconnected; return }
        guard KeyboardLink.hasPermission else { keyboard = .needsPermission; return }
        keyboardQueue.async {
            let state: Keyboard
            do { state = .ready(battery: Int(try KeyboardLink().read(.battery)[0])) } catch { state = .failed("\(error)") }
            DispatchQueue.main.async { if !self.isUploading { self.keyboard = state } }
        }
    }

    func requestPermission() {
        KeyboardLink.requestPermission()
        NSWorkspace.shared.open(URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    // MARK: Imagen

    func open(_ url: URL) {
        guard !isUploading else { return }
        fileURL = url
        name = url.deletingPathExtension().lastPathComponent
        upload = .idle
        reload()
    }

    // MARK: Galería

    func open(_ item: GalleryItem) {
        guard !isUploading else { return }
        applyingItem = true     // una sola recarga al final
        fit = item.fit
        background = item.background.flatMap(ScreenImage.Colour.init(hex:)).map {
            Color(.sRGB, red: Double($0.red) / 255, green: Double($0.green) / 255, blue: Double($0.blue) / 255)
        }
        applyingItem = false
        open(gallery.url(of: item))
        name = item.name
    }

    func saveToGallery() {
        guard let url = fileURL, let preview else { return }
        do {
            try gallery.save(url, name: name, fit: fit, background: background.flatMap(Self.screenColour)?.hex,
                             thumbnail: preview.animation.frames[0])
            galleryError = nil
        } catch { galleryError = "No se pudo guardar en la galería: \(error.localizedDescription)" }
    }

    func remove(_ item: GalleryItem) {
        do {
            try gallery.remove(item)
            galleryError = nil
        } catch { galleryError = "No se pudo quitar de la galería: \(error.localizedDescription)" }
    }

    private func reload() {
        guard !applyingItem, let url = fileURL else { return }
        let fit = fit, colour = background.flatMap(Self.screenColour)
        loadTask?.cancel()
        loadTask = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Preview, Error> in
                Result {
                    let animation = try ScreenAnimation(contentsOf: url, fit: fit, background: colour)
                    return Preview(animation: animation, images: try animation.asDisplayed().frames.map { try $0.cgImage() })
                }
            }.value
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let p): preview = p; loadError = nil
            case .failure(let e): preview = nil; loadError = "\(e)"
            }
        }
    }

    private static func screenColour(_ colour: Color) -> ScreenImage.Colour? {
        guard let c = NSColor(colour).usingColorSpace(.sRGB) else { return nil }
        func byte(_ v: CGFloat) -> UInt8 { UInt8((min(1, max(0, v)) * 255).rounded()) }
        return ScreenImage.Colour(red: byte(c.redComponent), green: byte(c.greenComponent), blue: byte(c.blueComponent))
    }

    // MARK: Subida

    func startUpload() {
        guard canUpload, let animation = preview?.animation else { return }
        upload = .running(done: 0, total: 1)
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled], reason: "Subida al teclado")
        keyboardQueue.async {
            let result = Result {
                try Self.send(animation) { done, total in
                    DispatchQueue.main.async { if self.isUploading { self.upload = .running(done: done, total: total) } }
                }
            }
            DispatchQueue.main.async {
                if let activity = self.activity { ProcessInfo.processInfo.endActivity(activity) }
                self.activity = nil
                switch result {
                case .success(let note):
                    self.upload = .finished(note: note)
                    self.saveToGallery()
                case .failure(let error): self.upload = .failed("\(error)")
                }
                self.refresh()
            }
        }
    }

    nonisolated static let backupFolder = supportFolder.appendingPathComponent("Copias", isDirectory: true)

    /// Guarda una copia de los ajustes y envía la animación una vez. Devuelve un aviso si algo no quedó como se esperaba.
    private nonisolated static func send(_ animation: ScreenAnimation, progress: (Int, Int) -> Void) throws -> String? {
        let link = try KeyboardLink()
        let info = try link.read(.deviceInfo), settings = try link.read(.settings), battery = try link.read(.battery)
        let now = Date()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true)
        let name = "ajustes-\(Int(now.timeIntervalSince1970 * 1000)).json"
        try encoder.encode(Snapshot(date: now, deviceInfo: info, settings: settings, battery: battery))
            .write(to: backupFolder.appendingPathComponent(name), options: .withoutOverwriting)

        let plan = try UploadPlan(animation, info: DeviceInfo(info), settings: SettingsTable(settings),
                                  date: now, calendar: Calendar(identifier: .gregorian))
        let report = try link.upload(plan) { done, total in
            if done % 100 == 0 || done == total { progress(done, total) }
        }
        guard try plan.newSettings.isStored(as: SettingsTable(link.read(.settings))) else {
            return "La imagen se envió, pero los ajustes finales no son los esperados."
        }
        return report.echoMismatches == 0 ? nil
            : "La imagen se envió, pero el teclado no confirmó bien \(report.echoMismatches) paquetes. Revisa cómo se ve."
    }
}
