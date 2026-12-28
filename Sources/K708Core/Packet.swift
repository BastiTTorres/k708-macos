// Formato de trama documentado en PeriHub (docs/protocols/redragon-k708.md).

public struct Packet: Equatable, Sendable {
    public static let size = 64
    public static let maxData = 0x38
    public static let reportID: UInt8 = 0x04

    public let bytes: [UInt8]

    public var command: UInt8 { bytes[3] }
    public var count: Int { Int(bytes[4]) }
    /// En `21` el byte 7 es la parte alta del offset; en las demás peticiones es cero.
    public var offset: Int { Int(bytes[5]) | Int(bytes[6]) << 8 | Int(bytes[7]) << 16 }

    /// `count` va aparte de `data` porque una lectura pide bytes sin enviarlos.
    init(command: UInt8, count: Int, offset: Int = 0, data: [UInt8] = []) {
        precondition((0...Self.maxData).contains(count) && data.count <= count)
        precondition((0...(command == 0x21 ? 0xFD_FFFF : 0xFFFF)).contains(offset))
        var b = [UInt8](repeating: 0, count: Self.size)
        b[0] = Self.reportID
        b[3] = command
        b[4] = UInt8(count)
        b[5] = UInt8(offset & 0xFF)
        b[6] = UInt8((offset >> 8) & 0xFF)
        b[7] = UInt8(offset >> 16)
        b.replaceSubrange(8..<(8 + data.count), with: data)
        let sum = b[3...].reduce(0) { $0 + Int($1) }
        b[1] = UInt8(sum & 0xFF)
        b[2] = UInt8((sum >> 8) & 0xFF)
        bytes = b
    }

    public enum ReplyMatch: Equatable {
        case unrelated              // otro informe u otra petición: ignorar
        case accepted([UInt8])
        case rejected(status: UInt8)
        case malformed
    }

    /// La respuesta repite comando, offset y checksum de la petición. El byte 7 es el status (00 = bien),
    /// salvo en `21`, donde puede repetir la parte alta del offset.
    public func match(reply: [UInt8]) -> ReplyMatch {
        guard reply.count == Self.size, reply[0] == Self.reportID,
              reply[3] == command, reply[5...6] == bytes[5...6] else { return .unrelated }
        // La respuesta a 23 trae el checksum a cero (04 00 00 23), comprobado en este teclado.
        let zeroChecksum = command == 0x23 && reply[1] == 0 && reply[2] == 0
        guard reply[1...2] == bytes[1...2] || zeroChecksum else { return .unrelated }
        guard reply[7] == 0 || reply[7] == bytes[7] else { return .rejected(status: reply[7]) }
        guard reply[4] == bytes[4] else { return .malformed }
        return .accepted(Array(reply[8..<(8 + count)]))
    }
}

/// No llegó ninguna respuesta válida. `ignored` son cabeceras del informe 04 (nunca de teclas) no reconocidas.
public struct NoReply: Error, CustomStringConvertible {
    public let ignored: [[UInt8]]
    public init(ignored: [[UInt8]]) { self.ignored = ignored }
    public var description: String {
        "sin respuesta a tiempo" + (ignored.isEmpty ? "; no llegó nada por el canal 04"
            : "; no reconocidas: " + ignored.map { hex($0) }.joined(separator: " | "))
    }
}

/// Las únicas lecturas que el transporte sabe enviar, todas vistas en las capturas. Escribir solo es posible con `UploadPlan`.
public enum ReadRequest: CaseIterable, Sendable {
    case deviceInfo, settings, battery

    public var packet: Packet {
        switch self {
        case .deviceInfo: return Packet(command: 0x03, count: 37)
        case .settings: return Packet(command: 0x05, count: SettingsTable.size)
        case .battery: return Packet(command: 0x1A, count: 6)
        }
    }
}

public func hex<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
    let digits = Array("0123456789abcdef")
    return bytes.map { "\(digits[Int($0 >> 4)])\(digits[Int($0 & 15)])" }.joined(separator: " ")
}

public func parseHex(_ text: String) -> [UInt8]? {
    let parts = text.split(separator: " ")
    let bytes = parts.compactMap { $0.count == 2 ? UInt8($0, radix: 16) : nil }
    return bytes.count == parts.count ? bytes : nil
}
