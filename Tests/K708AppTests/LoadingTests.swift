import Foundation
import K708Core
import Testing
@testable import K708App

/// Teclado simulado: anota lo que se le envía y puede esperar a que el test lo libere.
private final class FakeHardware: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [ScreenAnimation] = []
    let release = DispatchSemaphore(value: 0)
    var sent: [ScreenAnimation] { lock.withLock { log } }

    var hardware: AppModel.Hardware {
        .init(state: { .ready(battery: 50) }, send: { animation, _ in
            self.lock.withLock { self.log.append(animation) }
            self.release.wait()
            return nil
        })
    }
}

/// Dos GIF distintos en una carpeta temporal y un modelo con el primero ya cargado.
@MainActor private final class Bench {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("k708-\(UUID())")
    let keyboard = FakeHardware()
    let model: AppModel
    let first: URL, second: URL

    init() async throws {
        first = folder.appendingPathComponent("primero.gif")
        second = folder.appendingPathComponent("segundo.gif")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try ScreenAnimation(frames: [ScreenImage(red: 255), ScreenImage(green: 255)]).write(to: first)
        try ScreenAnimation(frames: [ScreenImage(blue: 255), ScreenImage(), ScreenImage(red: 255)]).write(to: second)
        model = AppModel(galleryFolder: folder.appendingPathComponent("Galeria"), hardware: keyboard.hardware)
        model.keyboard = .ready(battery: 50)
        model.open(first)
        try await wait { !self.model.isLoading }
        #expect(model.canUpload && model.canSave && model.preview?.source.name == "primero")
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func wait(_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<500 where !done() { try await Task.sleep(nanoseconds: 10_000_000) }
        try #require(done())
    }
}

@MainActor @Test func choosingAnotherFileBlocksUploadAndSaveUntilItIsReady() async throws {
    let b = try await Bench()
    b.model.open(b.second)
    // La vista previa aún es la anterior.
    #expect(b.model.isLoading && b.model.preview?.source.url == b.first)
    #expect(!b.model.canUpload && !b.model.canSave)
    b.model.startUpload()
    b.model.saveToGallery()
    #expect(b.model.upload == .idle && b.model.gallery.items.isEmpty)

    try await b.wait { !b.model.isLoading }
    #expect(b.keyboard.sent.isEmpty)
    #expect(b.model.canUpload && b.model.preview?.source.url == b.second && b.model.preview?.images.count == 3)
}

@MainActor @Test func changingFitOrBackgroundAlsoBlocks() async throws {
    let b = try await Bench()
    b.model.fit = .stretch
    #expect(b.model.isLoading && !b.model.canUpload && !b.model.canSave)
    try await b.wait { !b.model.isLoading }
    b.model.background = .red
    #expect(b.model.isLoading && !b.model.canUpload && !b.model.canSave)
    try await b.wait { !b.model.isLoading }
    #expect(b.model.preview?.source.fit == .stretch && b.model.preview?.source.background != nil)
}

@MainActor @Test func onlyTheLastSelectionWins() async throws {
    let b = try await Bench()
    for _ in 0..<10 { b.model.open(b.first); b.model.open(b.second) }
    try await b.wait { !b.model.isLoading }
    #expect(b.model.preview?.source.url == b.second)
    // Las cargas canceladas no deben cambiarla después.
    try await Task.sleep(nanoseconds: 300_000_000)
    #expect(b.model.preview?.source.url == b.second && !b.model.isLoading)
}

@MainActor @Test func aFileThatCannotBeReadLeavesNothingToUpload() async throws {
    let b = try await Bench()
    b.model.open(b.folder.appendingPathComponent("no-existe.gif"))
    try await b.wait { !b.model.isLoading }
    #expect(b.model.preview == nil && b.model.loadError != nil && !b.model.canUpload && !b.model.canSave)
}

@MainActor @Test func theUploadedImageIsTheOneSaved() async throws {
    let b = try await Bench()
    let shown = try #require(b.model.preview)
    b.model.startUpload()
    b.model.open(b.second)      // se ignora durante la subida
    b.model.fit = .stretch      // la interfaz lo impide; aun así no debe mezclarse
    try await b.wait { !b.model.isLoading && !b.keyboard.sent.isEmpty }
    b.keyboard.release.signal()
    try await b.wait { !b.model.isUploading }
    #expect(b.model.upload == .finished(note: nil) && b.keyboard.sent == [shown.animation])
    #expect(b.model.gallery.items.map(\.name) == ["primero"] && b.model.gallery.items.map(\.fit) == [.cover])
}
