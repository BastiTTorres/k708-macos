import Foundation
import Testing
@testable import K708HID

@Test func onlyOneProcessMayUseTheKeyboard() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("k708-\(UUID()).lock").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    var first: ProcessLock? = try ProcessLock(path: path)
    #expect(first != nil)
    #expect(throws: (any Error).self) { try ProcessLock(path: path) }
    first = nil
    _ = try ProcessLock(path: path)
}
