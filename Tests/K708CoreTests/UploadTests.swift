import Foundation
import Testing
@testable import K708Core

/// Teclado simulado: guarda ajustes e imagen y puede fallar en un comando concreto.
private final class FakeKeyboard {
    var settings: [UInt8]
    var screen = [UInt8](repeating: 0xEE, count: 65_536)
    var log: [UInt8] = []
    var failOn: (command: UInt8, offset: Int)?
    var ignoresSettings = false
    var silentPrepare = false
    var corruptsEchoAt: Int?

    init(_ s: SettingsTable) { settings = s.bytes }

    func send(_ p: Packet, _ timeout: TimeInterval) throws -> [UInt8] {
        log.append(p.command)
        if let f = failOn, f.command == p.command, f.offset == p.offset { throw K708Error("sin respuesta") }
        if silentPrepare, p.command == 0x23 { throw NoReply(ignored: []) }
        let data = Array(p.bytes[8..<(8 + p.count)])
        switch p.command {
        case 0x05: return settings
        case 0x06 where !ignoresSettings:
            settings = data
            settings[33] = 0    // como el teclado real
        case 0x21: screen.replaceSubrange(p.offset..<(p.offset + p.count), with: data)
        default: break
        }
        if p.command == 0x21, p.offset == corruptsEchoAt { return data.map { ~$0 } }
        return data
    }
}

private func makePlan() throws -> UploadPlan {
    var info = [UInt8](repeating: 0, count: 37)
    info.replaceSubrange(0..<2, with: [0xAA, 0x55])
    info.replaceSubrange(21..<25, with: [0x0F, 0x32, 0x1B, 0x51])
    info.replaceSubrange(31..<33, with: [240, 135])
    return try UploadPlan(ScreenAnimation(frames: [.testPattern()]), info: DeviceInfo(info),
                          settings: SettingsTable([UInt8](repeating: 7, count: 49)),
                          date: Date(timeIntervalSince1970: 1_798_459_200), calendar: Calendar(identifier: .gregorian))
}

@Test func uploadStoresImageAndSettings() throws {
    let plan = try makePlan(), keyboard = FakeKeyboard(plan.originalSettings)
    let report = try plan.run(send: keyboard.send)
    #expect(keyboard.screen == ScreenImage.testPattern().encoded())
    #expect(try plan.newSettings.isStored(as: SettingsTable(keyboard.settings)))
    #expect(report.echoMismatches == 0)
    #expect(keyboard.log.count == 1_176 + 1)    // el plan más la relectura de ajustes
}

@Test func wrongEchoesAreCounted() throws {
    let plan = try makePlan(), keyboard = FakeKeyboard(plan.originalSettings)
    keyboard.corruptsEchoAt = 0x38
    #expect(try plan.run(send: keyboard.send).echoMismatches == 1)
}

@Test func uploadStopsBeforeErasingIfSettingsDidNotStick() throws {
    let plan = try makePlan(), keyboard = FakeKeyboard(plan.originalSettings)
    keyboard.ignoresSettings = true
    #expect(throws: K708Error.self) { try plan.run(send: keyboard.send) }
    #expect(keyboard.log == [0x01, 0x06, 0x02, 0x05, 0x02])
}

@Test func uploadNeverRetries() throws {
    let plan = try makePlan()
    let prepare = FakeKeyboard(plan.originalSettings)
    prepare.failOn = (0x23, 0)
    #expect(throws: K708Error.self) { try plan.run(send: prepare.send) }
    #expect(prepare.log == [0x01, 0x06, 0x02, 0x05, 0x23, 0x02])

    let data = FakeKeyboard(plan.originalSettings)
    data.failOn = (0x21, 0x70)
    #expect(throws: K708Error.self) { try plan.run(send: data.send) }
    #expect(data.log == [0x01, 0x06, 0x02, 0x05, 0x23, 0x21, 0x21, 0x21, 0x02])
}

@Test func silenceAfterPrepareContinuesButTheFirstBlockMustAnswer() throws {
    let plan = try makePlan(), keyboard = FakeKeyboard(plan.originalSettings)
    keyboard.silentPrepare = true
    #expect(try plan.run(send: keyboard.send).prepareNote != nil)
    #expect(keyboard.screen == ScreenImage.testPattern().encoded())

    let stuck = FakeKeyboard(plan.originalSettings)
    stuck.silentPrepare = true
    stuck.failOn = (0x21, 0)
    #expect(throws: K708Error.self) { try plan.run(send: stuck.send) }
    #expect(stuck.log == [0x01, 0x06, 0x02, 0x05, 0x23, 0x21, 0x02])
}

@Test func onlyPrepareMayAnswerWithZeroChecksum() {
    let prepare = Packet(command: 0x23, count: 0)
    var reply = prepare.bytes
    #expect(prepare.match(reply: reply) == .accepted([]))
    reply[1] = 0
    #expect(prepare.match(reply: reply) == .accepted([]))
    reply[7] = 0xFF
    #expect(prepare.match(reply: reply) == .rejected(status: 0xFF))
    let end = Packet(command: 0x02, count: 0)
    var other = end.bytes; other[1] = 0
    #expect(end.match(reply: other) == .unrelated)
}

@Test func onlyTheScreenModeByteMayReadBackAsZero() throws {
    let sent = try makePlan().newSettings
    var read = sent.bytes
    #expect(try sent.isStored(as: SettingsTable(read)))
    read[33] = 0
    #expect(try sent.isStored(as: SettingsTable(read)))
    read[33] = 2
    #expect(try !sent.isStored(as: SettingsTable(read)))
    read[33] = 0; read[34] = 59
    #expect(try !sent.isStored(as: SettingsTable(read)))
}
