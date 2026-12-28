import Foundation
import Testing
@testable import K708Core

// Bytes copiados de docs/protocols/redragon-k708.md (PeriHub, MIT) y de lecturas de este teclado.
private let infoFromPeriHub = parseHex("aa 55 00 00 03 80 18 00 02")! + [UInt8](repeating: 0, count: 12)
    + parseHex("0f 32 1b 51 00 01 00 06 02 06 f0 87 03 12 55 00")!
private let settingsFromKeyboard = parseHex("""
    00 0a 05 03 00 ff ff ff ff 00 00 00 00 b4 00 ff ff ff 00 00 ff 00 00 00 00 00 00 00 00 00 00 ff 00 00 3b \
    07 18 08 04 28 05 26 00 64 00 00 00 ff 00
    """)!

private var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}
private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private func reply(to p: Packet, data: [UInt8] = [], status: UInt8 = 0) -> [UInt8] {
    var r = Array(p.bytes[0..<8]) + data + [UInt8](repeating: 0, count: 56 - data.count)
    r[7] = status
    return r
}

@Test func headersMatchTheCaptures() {
    #expect(hex(Packet(command: 0x01, count: 0).bytes.prefix(8)) == "04 01 00 01 00 00 00 00")
    #expect(hex(Packet(command: 0x02, count: 0).bytes.prefix(8)) == "04 02 00 02 00 00 00 00")
    #expect(hex(Packet(command: 0x23, count: 0).bytes.prefix(8)) == "04 23 00 23 00 00 00 00")
    #expect(hex(Packet(command: 0x03, count: 7).bytes.prefix(8)) == "04 0a 00 03 07 00 00 00")
    #expect(hex(ReadRequest.settings.packet.bytes.prefix(8)) == "04 36 00 05 31 00 00 00")
    #expect(hex(ReadRequest.battery.packet.bytes.prefix(8)) == "04 20 00 1a 06 00 00 00")
}

@Test func onlyReadCommandsCanBeRequested() {
    #expect(Set(ReadRequest.allCases.map(\.packet.command)) == [0x03, 0x05, 0x1A])
    #expect(ReadRequest.allCases.allSatisfy { $0.packet.bytes[8...].allSatisfy { $0 == 0 } })
}

@Test func repliesAreCheckedAgainstTheRequest() {
    let p = ReadRequest.battery.packet
    #expect(p.match(reply: reply(to: p, data: [0x51, 1])) == .accepted([0x51, 1, 0, 0, 0, 0]))
    #expect(p.match(reply: reply(to: p, status: 0xFF)) == .rejected(status: 0xFF))
    // Un informe de teclas (ID 01), otra petición y la respuesta "ff" del receptor se ignoran.
    #expect(p.match(reply: [1] + [UInt8](repeating: 0, count: 63)) == .unrelated)
    #expect(p.match(reply: reply(to: ReadRequest.settings.packet)) == .unrelated)
    var receiver = reply(to: p); receiver[3] = 0xFF
    #expect(p.match(reply: receiver) == .unrelated)
    var short = reply(to: p); short[4] = 5
    #expect(p.match(reply: short) == .malformed)
}

@Test func deviceInfoIsDecoded() throws {
    let info = try DeviceInfo(infoFromPeriHub)
    #expect(info.vendorID == 0x320F && info.productID == 0x511B)
    #expect(info.screenWidth == 240 && info.screenHeight == 135)
    #expect(throws: K708Error.self) { try DeviceInfo([1, 2, 3]) }
}

@Test func preparingSettingsOnlyTouchesScreenAndClock() throws {
    let old = try SettingsTable(settingsFromKeyboard)
    #expect(old.frameCount == 59 && old.frameInterval == 100)
    // Ejemplo de PeriHub: miércoles 23-12-26, 23:06:50.
    let new = try old.prepared(for: ScreenAnimation(frames: [ScreenImage()]), at: date("2026-12-23T23:06:50Z"), calendar: utc)
    #expect(hex(new.bytes[33..<42]) == "01 01 50 06 23 03 23 12 26")
    #expect(new.bytes[..<33] == old.bytes[..<33] && new.bytes[42...] == old.bytes[42...])
}

@Test func solidRedMatchesTheCapture() {
    let e = ScreenImage(red: 255).encoded()
    #expect(e.count == 65_536)
    #expect(stride(from: 0, to: 64_800, by: 2).allSatisfy { e[$0] == 0xF8 && e[$0 + 1] == 0 })
    #expect(e[64_800...].count == 736 && e[64_800...].allSatisfy { $0 == 0 })
}

@Test func rgb565IsBigEndian() {
    #expect(ScreenImage(green: 255).encoded().prefix(2) == [0x07, 0xE0])
    #expect(ScreenImage(blue: 255).encoded().prefix(2) == [0x00, 0x1F])
    #expect(ScreenImage(red: 0x12, green: 0x34, blue: 0x56).encoded().prefix(2) == [0x11, 0xAA])
}

@Test func pngRoundTripKeepsOrientationAndColour() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("k708-\(UUID()).png")
    defer { try? FileManager.default.removeItem(at: url) }
    let pattern = ScreenImage.testPattern()
    try pattern.writePNG(to: url)
    for fit in [ScreenImage.Fit.cover, .contain, .stretch] {
        #expect(try ScreenAnimation(contentsOf: url, fit: fit).frames == [pattern])
    }
}

@Test func planFollowsTheCapturedSequence() throws {
    let image = ScreenImage.testPattern(), old = try SettingsTable(settingsFromKeyboard)
    let plan = try UploadPlan(ScreenAnimation(frames: [image]), info: DeviceInfo(infoFromPeriHub), settings: old,
                              date: date("2026-12-28T12:00:00Z"), calendar: utc)
    let packets = plan.steps.map(\.packet)
    #expect(packets.count == 4 + 1_171 + 1)
    #expect(packets.prefix(4).map(\.command) == [0x01, 0x06, 0x02, 0x23])
    #expect(packets.last?.command == 0x02)

    let data = packets[4..<1_175]
    #expect(data.allSatisfy { $0.command == 0x21 && $0.bytes[7] == 0 })
    #expect(data.last!.offset == 0xFFF0 && data.last!.count == 0x10)
    #expect(data.dropLast().last!.offset == 0xFFB8)

    // Teclado simulado: reconstruye la memoria de pantalla a partir de los paquetes.
    var memory = [UInt8](repeating: 0xEE, count: 65_536)
    for p in data { memory.replaceSubrange(p.offset..<(p.offset + p.count), with: p.bytes[8..<(8 + p.count)]) }
    #expect(memory == image.encoded())
}

@Test func planRefusesAnotherScreen() throws {
    var other = infoFromPeriHub
    other[32] = 136
    let info = try DeviceInfo(other), settings = try SettingsTable(settingsFromKeyboard)
    #expect(throws: K708Error.self) {
        try UploadPlan(ScreenAnimation(frames: [ScreenImage()]), info: info, settings: settings, date: Date(), calendar: utc)
    }
}

@Test func snapshotRoundTrips() throws {
    let s = Snapshot(date: Date(), deviceInfo: infoFromPeriHub, settings: settingsFromKeyboard, battery: [0x51, 1, 0, 0, 0, 0])
    let back = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(s))
    #expect(try back.decoded().settings.bytes == settingsFromKeyboard)
}
