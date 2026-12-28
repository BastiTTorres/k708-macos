import AppKit
import K708Core
import SwiftUI
import Testing
@testable import K708App

/// Dibuja la ventana sin mostrarla. Con K708_RENDER=carpeta guarda los PNG para revisarlos.
@MainActor private func render(_ name: String, _ model: AppModel) throws {
    _ = NSApplication.shared
    let view = NSHostingView(rootView: ContentView(model: model).background(Color(nsColor: .windowBackgroundColor)))
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: .titled,
                          backing: .buffered, defer: false)
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    #expect(view.bounds.width == 520 && view.bounds.height > 300)
    if let folder = ProcessInfo.processInfo.environment["K708_RENDER"] {
        try rep.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }
}

/// Galería en una carpeta temporal, para no tocar la del usuario.
@MainActor private func emptyModel() -> AppModel {
    AppModel(galleryFolder: FileManager.default.temporaryDirectory.appendingPathComponent("k708-\(UUID())"),
             hardware: .init(state: { .disconnected }, send: { _, _ in throw K708Error("sin teclado en los tests") }))
}

@MainActor private func ready() throws -> AppModel {
    let model = emptyModel(), animation = try ScreenAnimation.testPattern()
    let source = AppModel.Source(url: URL(fileURLWithPath: "/nada.gif"), name: "nada", fit: .cover, background: nil)
    model.preview = .init(source: source, animation: animation, images: try animation.frames.map { try $0.cgImage() })
    model.keyboard = .ready(battery: 96)
    return model
}

@MainActor @Test func everyStateRenders() throws {
    let empty = emptyModel()
    empty.keyboard = .needsPermission
    try render("permiso", empty)
    #expect(!empty.canUpload)

    let model = try ready()
    #expect(model.canUpload)
    try render("listo", model)
    model.upload = .running(done: 3_000, total: 9_368)
    #expect(!model.canUpload)
    try render("subiendo", model)
    model.upload = .finished(note: nil)
    try render("terminado", model)
    model.upload = .failed("detenido en el paquete 3 (prepare): sin respuesta a tiempo")
    try render("error", model)
}

@MainActor @Test func uploadNeedsKeyboardAndImage() throws {
    let model = try ready()
    for state in [AppModel.Keyboard.checking, .disconnected, .needsPermission, .failed("x")] {
        model.keyboard = state
        #expect(!model.canUpload)
    }
    model.keyboard = .ready(battery: 50)
    model.preview = nil
    #expect(!model.canUpload)
}

@MainActor @Test func openingAFileBuildsThePreview() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("k708-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("animación.gif")
    try ScreenAnimation.testPattern().write(to: url)
    let model = emptyModel()
    defer { try? FileManager.default.removeItem(at: model.gallery.folder) }
    model.open(url)
    try await waitForPreview(model)
    #expect(model.preview?.images.count == 8 && model.loadError == nil)

    // Guardar dos variantes, repetir una y volver a abrirla con sus opciones.
    model.saveToGallery()
    model.background = Color(.sRGB, red: 0x1A / 255, green: 0x1A / 255, blue: 0x2E / 255)
    model.fit = .trim
    model.preview = nil
    try await waitForPreview(model)
    model.saveToGallery()
    model.saveToGallery()
    #expect(model.gallery.items.map(\.fit) == [.trim, .cover] && model.galleryError == nil)
    #expect(model.gallery.items[0].background == "1a1a2e" && model.gallery.items[1].background == nil)
    model.keyboard = .ready(battery: 96)
    try render("galeria", model)

    model.preview = nil
    model.open(model.gallery.items[1])
    try await waitForPreview(model)
    #expect(model.fit == .cover && model.background == nil && model.preview?.images.count == 8)

    // Lo guardado sobrevive a reiniciar la app, y quitar un elemento no toca el original ni el resto.
    var reloaded = Gallery(folder: model.gallery.folder)
    #expect(reloaded.items.map(\.id) == model.gallery.items.map(\.id))
    try reloaded.remove(reloaded.items[0])
    #expect(Gallery(folder: reloaded.folder).items.map(\.fit) == [.cover])
    #expect(FileManager.default.fileExists(atPath: url.path))
}

@Test func galleryIgnoresEntriesThatPointOutside() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("k708-\(UUID())")
    let folder = root.appendingPathComponent("Galeria")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try Data().write(to: root.appendingPathComponent("ajeno.png"))
    try Data().write(to: folder.appendingPathComponent("ab.png"))
    for (n, entry) in [("ab", "../ajeno.png"), ("ab", ".."), ("../ajeno", "../ajeno.png"), ("", ".."), ("ab", "ab.png")].enumerated() {
        let item = GalleryItem(id: entry.0, name: "x", file: entry.1, fit: .cover, background: nil, date: Date())
        try JSONEncoder().encode(item).write(to: folder.appendingPathComponent("\(n).json"))
    }
    #expect(Gallery(folder: folder).items.map(\.file) == ["ab.png"])
}

@MainActor private func waitForPreview(_ model: AppModel) async throws {
    for _ in 0..<200 where model.preview == nil { try await Task.sleep(nanoseconds: 20_000_000) }
}
