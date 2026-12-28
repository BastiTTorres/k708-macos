import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import K708Core

private let info = [0xAA, 0x55] + [UInt8](repeating: 0, count: 19) + [0x0F, 0x32, 0x1B, 0x51]
    + [UInt8](repeating: 0, count: 6) + [240, 135, 0, 0, 90, 0]

private func plan(_ a: ScreenAnimation) throws -> UploadPlan {
    try UploadPlan(a, info: DeviceInfo(info), settings: SettingsTable([UInt8](repeating: 0, count: 49)),
                   date: Date(), calendar: Calendar(identifier: .gregorian))
}

/// Lo que este teclado guardó tras subir 8 frames de 400 ms (capturas/ajustes-tras-gif-2026-12-28.json).
@Test func animationSettingsMatchOurCapture() throws {
    let ours = try plan(.testPattern()).newSettings
    #expect(ours.bytes[33] == 2 && ours.bytes[34] == 0x08)
    #expect(ours.bytes[43] == 0x90 && ours.bytes[44] == 0x01)
}

/// Un GIF muy comprimido puede declarar un tamaño que agote la memoria al recortarlo.
@Test func oversizedGifIsRejected() throws {
    func load(width: Int) throws -> ScreenAnimation {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("k708-\(UUID()).gif")
        defer { try? FileManager.default.removeItem(at: url) }
        let context = CGContext(data: nil, width: width, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, 2, nil)!
        for shade in [0.2, 0.8] {
            context.setFillColor(red: shade, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: 8))
            CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        }
        #expect(CGImageDestinationFinalize(destination))
        return try ScreenAnimation(contentsOf: url, fit: .trim)
    }
    #expect(try load(width: 4096).frames.count == 2)
    let error = #expect(throws: K708Error.self) { try load(width: 4097) }
    #expect(error?.description.contains("4096x4096") == true)
}

/// Los bloques de 56 bytes no se alinean con los segmentos de 65.536: cada uno empieza en el siguiente múltiplo de 56.
@Test func chunksContinueAcrossSegments() throws {
    let data = try plan(.testPattern()).steps.map(\.packet).filter { $0.command == 0x21 }
    var next = 0
    for packet in data {
        #expect(packet.offset == next)
        next += packet.count
    }
    #expect(next == 8 * 65_536)
    for i in 0..<8 {
        let first = try #require(data.first { $0.bytes[7] == UInt8(i) })
        #expect(first.offset == (i * 65_536 + 55) / 56 * 56)
    }
}

@Test func simulatedKeyboardStoresEveryFrame() throws {
    let animation = try ScreenAnimation.testPattern(), p = try plan(animation)
    var memory = [UInt8](repeating: 0xEE, count: 8 * 65_536), settings: [UInt8] = []
    _ = try p.run(send: { packet, _ in
        let data = Array(packet.bytes[8..<(8 + packet.count)])
        switch packet.command {
        case 0x05: return settings
        case 0x06: settings = data
        case 0x21: memory.replaceSubrange(packet.offset..<(packet.offset + data.count), with: data)
        default: break
        }
        return data
    })
    #expect(memory == animation.encoded())
}

@Test func dataRepliesMayRepeatTheHighOffsetByte() {
    let p = Packet(command: 0x21, count: 1, offset: 0x02_0010, data: [9])
    var reply = p.bytes
    #expect(p.match(reply: reply) == .accepted([9]))
    reply[7] = 0
    #expect(p.match(reply: reply) == .accepted([9]))
    for bad in [1, 0xFE, 0xFF] as [UInt8] {
        reply[7] = bad
        #expect(p.match(reply: reply) == .rejected(status: bad))
    }
}

@Test func gifIsReadWithTimingAndSampledEvenly() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("k708-\(UUID()).gif")
    defer { try? FileManager.default.removeItem(at: url) }
    let original = try ScreenAnimation.testPattern()
    try original.write(to: url)
    let all = try ScreenAnimation(contentsOf: url, fit: .cover)
    #expect(all.frames.count == 8 && all.interval == 400)
    let half = try ScreenAnimation(contentsOf: url, fit: .cover, limit: 4)
    #expect(half.interval == 800 && half.frames == [0, 2, 4, 6].map { all.frames[$0] })
}

@Test func frameLimitsAreEnforced() throws {
    #expect(throws: K708Error.self) { try ScreenAnimation(frames: []) }
    #expect(throws: K708Error.self) { try ScreenAnimation(frames: Array(repeating: ScreenImage(), count: 60)) }
    #expect(throws: K708Error.self) { try ScreenAnimation(frames: [ScreenImage()], interval: 5) }
}

@Test func trimRemovesTheMarginAndKeepsProportions() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("k708-\(UUID()).png")
    defer { try? FileManager.default.removeItem(at: url) }
    // Cuadro rojo de 40x40 descentrado sobre blanco: debe quedar centrado, cuadrado y casi tan alto como la pantalla.
    var source = ScreenImage(red: 255, green: 255, blue: 255)
    source.fill(x: 10..<50, y: 80..<120, 255, 0, 0)
    try source.writePNG(to: url)
    let image = try ScreenAnimation(contentsOf: url, fit: .trim).frames[0]
    func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(image.rgb[((y * 240 + x) * 3)..<((y * 240 + x) * 3 + 3)]) }
    #expect(pixel(120, 67) == [255, 0, 0])
    #expect(pixel(120, 10) == [255, 0, 0] && pixel(120, 124) == [255, 0, 0])
    #expect(pixel(65, 67) == [255, 0, 0] && pixel(175, 67) == [255, 0, 0])
    #expect(pixel(45, 67) == [255, 255, 255] && pixel(195, 67) == [255, 255, 255])
}
