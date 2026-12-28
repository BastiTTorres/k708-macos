import Foundation

public struct K708Error: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// Respuesta de 37 bytes al comando 03. Solo se interpretan los campos con evidencia.
public struct DeviceInfo: Equatable {
    public let vendorID, productID: Int
    public let screenWidth, screenHeight: Int
    /// Byte 35. Que sea el máximo de frames es una hipótesis de terceros, sin verificar.
    public let possibleMaxFrames: Int

    public init(_ b: [UInt8]) throws {
        guard b.count == 37, b[0] == 0xAA, b[1] == 0x55 else {
            throw K708Error("respuesta de información inesperada: \(hex(b))")
        }
        vendorID = Int(b[22]) << 8 | Int(b[21])
        productID = Int(b[24]) << 8 | Int(b[23])
        screenWidth = Int(b[31])
        screenHeight = Int(b[32])
        possibleMaxFrames = Int(b[35])
    }
}

/// Tabla de 49 bytes (05 lee, 06 escribe): iluminación, pantalla y reloj.
public struct SettingsTable: Equatable {
    public static let size = 49
    static let screenMode = 33, frameCount = 34, clock = 35..<42, interval = 43

    public private(set) var bytes: [UInt8]

    public init(_ b: [UInt8]) throws {
        guard b.count == Self.size else {
            throw K708Error("la tabla debe tener \(Self.size) bytes, no \(b.count)")
        }
        bytes = b
    }

    public var lightingMode: Int { Int(bytes[1]) }
    public var brightness: Int { Int(bytes[2]) }
    public var speed: Int { Int(bytes[3]) }
    public var screenMode: Int { Int(bytes[Self.screenMode]) }
    public var frameCount: Int { Int(bytes[Self.frameCount]) }
    public var frameInterval: Int { Int(bytes[Self.interval]) | Int(bytes[Self.interval + 1]) << 8 }

    /// BCD: segundos, minutos, horas, día de semana, día, mes, año.
    public var clockText: String {
        let c = bytes[Self.clock].map { hex([$0]) }
        return "20\(c[6])-\(c[5])-\(c[4]) \(c[2]):\(c[1]):\(c[0]) (día de semana \(c[3]))"
    }

    /// Lo que las capturas escriben antes de subir: p[33] (01 imagen, 02 animación), p[34] (frames),
    /// p[43-44] (ms por frame, solo en animaciones) y la hora.
    /// El resto queda como se leyó. Toda escritura 06 pone el reloj en hora, no se puede omitir.
    public func prepared(for animation: ScreenAnimation, at date: Date, calendar: Calendar) -> SettingsTable {
        var t = self
        let count = animation.frames.count
        t.bytes[Self.screenMode] = count > 1 ? 2 : 1
        t.bytes[Self.frameCount] = UInt8(count)
        if count > 1 {
            t.bytes[Self.interval] = UInt8(animation.interval & 0xFF)
            t.bytes[Self.interval + 1] = UInt8(animation.interval >> 8)
        }
        let c = calendar.dateComponents([.second, .minute, .hour, .weekday, .day, .month, .year], from: date)
        func bcd(_ n: Int) -> UInt8 { UInt8((n / 10) << 4 | (n % 10)) }
        // Visto: miércoles = 3 y jueves = 4. Domingo = 0 es una suposición (podría ser 7).
        let fields = [c.second!, c.minute!, c.hour!, c.weekday! - 1, c.day!, c.month!, c.year! % 100]
        t.bytes.replaceSubrange(Self.clock, with: fields.map(bcd))
        return t
    }

    /// Compara lo escrito con lo releído. El firmware 1.03 devuelve p[33]=00 tras escribir 01 (visto el 2026-12-28);
    /// solo se tolera ese caso.
    public func isStored(as read: SettingsTable) -> Bool {
        var expected = self
        if read.bytes[Self.screenMode] == 0 { expected.bytes[Self.screenMode] = 0 }
        return expected == read
    }

    public func differences(from other: SettingsTable) -> [String] {
        (0..<Self.size).filter { bytes[$0] != other.bytes[$0] }
            .map { "p[\($0)]: \(hex([other.bytes[$0]])) → \(hex([bytes[$0]]))" }
    }
}

/// Copia local de las lecturas. No contiene información de teclas.
public struct Snapshot: Codable, Equatable {
    public var date: String
    public var deviceInfo: String
    public var settings: String
    public var battery: String

    public init(date: Date, deviceInfo: [UInt8], settings: [UInt8], battery: [UInt8]) {
        self.date = ISO8601DateFormatter().string(from: date)
        self.deviceInfo = hex(deviceInfo)
        self.settings = hex(settings)
        self.battery = hex(battery)
    }

    public func decoded() throws -> (info: DeviceInfo, settings: SettingsTable) {
        guard let i = parseHex(deviceInfo), let s = parseHex(settings) else {
            throw K708Error("la copia contiene hexadecimal inválido")
        }
        return (try DeviceInfo(i), try SettingsTable(s))
    }
}
