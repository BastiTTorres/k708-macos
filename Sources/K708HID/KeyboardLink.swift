import Foundation
import IOKit
import IOKit.hid
import K708Core

/// Canal HID de proveedor (FF1C/92, report ID 04) del K708 Pro por cable.
///
/// macOS agrupa esa colección con el teclado, así que al abrirla también llegan informes de teclas.
/// Se descartan por su report ID antes de mirarlos y el buffer se borra tras cada informe.
/// Nunca se abre en exclusiva y solo se pueden enviar un `ReadRequest` o un `UploadPlan`.
public final class KeyboardLink {
    static let vendorID = 0x320F, wiredProductID = 0x511B, receiverProductID = 0x511C

    // Fragmento del descriptor que identifica la colección: página FF1C, uso 92, report ID 04.
    private static let signature = Data([
        0x06, 0x1C, 0xFF, 0x09, 0x92, 0xA1, 0x01, 0x85, 0x04, 0x19, 0x00, 0x2A, 0xFF, 0x00, 0x15, 0x00, 0x26,
        0xFF, 0x00, 0x75, 0x08, 0x95, 0x3F, 0x91, 0x00, 0x19, 0x00, 0x2A, 0xFF, 0x00, 0x81, 0x00, 0xC0,
    ])

    private final class Inbox {
        var request: Packet?
        var result: Packet.ReplyMatch?
        var ignored: [[UInt8]] = []
    }

    private let device: IOHIDDevice
    private let inbox = Inbox()
    private let buffer: UnsafeMutablePointer<UInt8>
    private let lock: ProcessLock
    private var isOpen = false

    // MARK: Enumeración (no abre nada)

    private static func devices() -> [IOHIDDevice] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: vendorID] as CFDictionary)
        return Array(IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? [])
    }

    private static func number(_ device: IOHIDDevice, _ key: String) -> Int {
        IOHIDDeviceGetProperty(device, key as CFString) as? Int ?? -1
    }

    private static func isCommandChannel(_ device: IOHIDDevice) -> Bool {
        let descriptor = IOHIDDeviceGetProperty(device, kIOHIDReportDescriptorKey as CFString) as? Data
        return number(device, kIOHIDProductIDKey) == wiredProductID
            && number(device, kIOHIDMaxInputReportSizeKey) == Packet.size
            && number(device, kIOHIDMaxOutputReportSizeKey) == Packet.size
            && descriptor?.range(of: signature) != nil
    }

    public static func describeDevices() -> [String] {
        devices().map { d in
            let pid = number(d, kIOHIDProductIDKey)
            let kind = pid == wiredProductID ? "teclado por cable" : pid == receiverProductID ? "receptor 2.4G" : "otro"
            return String(format: "%04x:%04x  página %04x uso %04x  ", vendorID, pid,
                          number(d, kIOHIDPrimaryUsagePageKey), number(d, kIOHIDPrimaryUsageKey))
                + kind + (isCommandChannel(d) ? "  ← canal de comandos" : "")
        }.sorted()
    }

    public static var isConnected: Bool { devices().contains(where: isCommandChannel) }

    // MARK: Permiso de Monitorización de entrada

    /// Consulta el permiso sin mostrar ningún diálogo.
    public static var hasPermission: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    /// Hace que macOS pida el permiso. Llamar solo cuando el usuario lo solicite.
    public static func requestPermission() { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }

    // MARK: Conexión

    public init() throws {
        let found = Self.devices().filter(Self.isCommandChannel)
        guard found.count == 1 else {
            throw K708Error("se esperaba un K708 Pro por cable y hay \(found.count)")
        }
        device = found[0]
        guard Self.hasPermission else {
            throw K708Error("""
                falta el permiso Monitorización de entrada para la app que ejecuta este comando \
                (Ajustes del Sistema › Privacidad y seguridad › Monitorización de entrada)
                """)
        }
        lock = try ProcessLock()
        buffer = .allocate(capacity: Packet.size)
        let status = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard status == kIOReturnSuccess else {
            throw K708Error(String(format: "IOHIDDeviceOpen devolvió 0x%08x", UInt32(bitPattern: status)))
        }
        isOpen = true
        IOHIDDeviceRegisterInputReportCallback(device, buffer, Packet.size, { context, result, _, _, id, report, length in
            defer { memset(report, 0, length) }
            guard result == kIOReturnSuccess, id == UInt32(Packet.reportID), length == Packet.size else { return }
            let inbox = Unmanaged<Inbox>.fromOpaque(context!).takeUnretainedValue()
            guard inbox.result == nil, let request = inbox.request else { return }
            let reply = Array(UnsafeBufferPointer(start: report, count: length))
            let match = request.match(reply: reply)
            if match == .unrelated {
                if inbox.ignored.count < 8 { inbox.ignored.append(Array(reply.prefix(8))) }
            } else {
                inbox.result = match
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
        }, Unmanaged.passUnretained(inbox).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
    }

    deinit {
        if isOpen {
            // Sin callback antes de liberar el buffer y el buzón a los que apunta.
            IOHIDDeviceRegisterInputReportCallback(device, buffer, Packet.size, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        buffer.deallocate()
    }

    /// Una petición, una respuesta. Sin reintentos: el primer fallo se informa.
    public func read(_ request: ReadRequest) throws -> [UInt8] {
        do { return try exchange(request.packet, timeout: 2) } catch { throw K708Error("\(request): \(error)") }
    }

    /// ESCRIBE en el teclado: cambia los ajustes de pantalla y reloj y reemplaza la imagen.
    public func upload(_ plan: UploadPlan, progress: (Int, Int) -> Void) throws -> UploadPlan.Report {
        try plan.run(send: { try self.exchange($0, timeout: $1) }, progress: progress)
    }

    private func exchange(_ packet: Packet, timeout: TimeInterval) throws -> [UInt8] {
        inbox.request = packet
        inbox.result = nil
        inbox.ignored = []
        defer { inbox.request = nil }
        let status = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(Packet.reportID),
                                          packet.bytes, packet.bytes.count)
        guard status == kIOReturnSuccess else {
            throw K708Error(String(format: "IOHIDDeviceSetReport devolvió 0x%08x", UInt32(bitPattern: status)))
        }
        let deadline = Date(timeIntervalSinceNow: timeout)
        while inbox.result == nil, deadline.timeIntervalSinceNow > 0 {
            CFRunLoopRunInMode(.defaultMode, deadline.timeIntervalSinceNow, false)
        }
        switch inbox.result {
        case .accepted(let data): return data
        case .rejected(let code): throw K708Error("el teclado respondió con error \(hex([code]))")
        case .malformed: throw K708Error("respuesta con longitud inesperada")
        case .unrelated, nil: throw NoReply(ignored: inbox.ignored)
        }
    }
}
