import CoreGraphics
import Foundation
import ImageIO

/// Imagen de 240x135 en RGB888, fila superior primero.
public struct ScreenImage: Equatable, Sendable {
    public static let width = 240, height = 135
    public static let pixelBytes = width * height * 2   // 64.800
    public static let uploadBytes = 65_536              // con 736 de relleno

    /// `trim` quita el margen vacío y encaja el resto completo, sin deformar.
    public enum Fit: String, CaseIterable, Codable, Sendable { case cover, contain, stretch, trim }

    /// Color para las franjas y las zonas transparentes.
    public struct Colour: Equatable, Sendable {
        public let red, green, blue: UInt8
        public static let black = Colour(red: 0, green: 0, blue: 0)
        public init(red: UInt8, green: UInt8, blue: UInt8) { (self.red, self.green, self.blue) = (red, green, blue) }
        public var hex: String { [red, green, blue].map { K708Core.hex([$0]) }.joined() }
        /// Seis dígitos hexadecimales, por ejemplo 1a1a2e.
        public init?(hex: String) {
            guard hex.count == 6, let n = UInt32(hex, radix: 16) else { return nil }
            self.init(red: UInt8(n >> 16), green: UInt8(n >> 8 & 0xFF), blue: UInt8(n & 0xFF))
        }
    }

    public private(set) var rgb: [UInt8]

    public init(red: UInt8 = 0, green: UInt8 = 0, blue: UInt8 = 0) {
        rgb = (0..<(Self.width * Self.height)).flatMap { _ in [red, green, blue] }
    }

    public mutating func fill(x: Range<Int>, y: Range<Int>, _ r: UInt8, _ g: UInt8, _ b: UInt8) {
        for row in y.clamped(to: 0..<Self.height) {
            for col in x.clamped(to: 0..<Self.width) {
                let i = (row * Self.width + col) * 3
                rgb[i] = r; rgb[i + 1] = g; rgb[i + 2] = b
            }
        }
    }

    static func cgImage(contentsOf url: URL) throws -> CGImage {
        // El "thumbnail" aplica la orientación EXIF; el tamaño máximo evita decodificar de más.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw K708Error("no se pudo leer la imagen \(url.path)")
        }
        return image
    }

    /// `content` es la zona a encajar con `trim`, en píxeles de la imagen y con origen arriba a la izquierda.
    init(_ image: CGImage, fit: Fit, background: Colour = .black, content: CGRect? = nil) throws {
        let w = CGFloat(Self.width), h = CGFloat(Self.height)
        var size = CGSize(width: w, height: h)
        var origin: CGPoint?
        if fit == .trim, let c = content {
            let s = min(w / c.width, h / c.height)
            size = CGSize(width: CGFloat(image.width) * s, height: CGFloat(image.height) * s)
            origin = CGPoint(x: w / 2 - c.midX * s, y: h / 2 - (CGFloat(image.height) - c.midY) * s)
        } else if fit != .stretch {
            let sx = w / CGFloat(image.width), sy = h / CGFloat(image.height)
            let s = fit == .cover ? max(sx, sy) : min(sx, sy)
            size = CGSize(width: CGFloat(image.width) * s, height: CGFloat(image.height) * s)
        }
        var rgba = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: Self.width, height: Self.height, bitsPerComponent: 8,
                bytesPerRow: Self.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.setFillColor(red: CGFloat(background.red) / 255, green: CGFloat(background.green) / 255,
                                 blue: CGFloat(background.blue) / 255, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let start = origin ?? CGPoint(x: (w - size.width) / 2, y: (h - size.height) / 2)
            context.draw(image, in: CGRect(origin: start, size: size))
            return true
        }
        guard drawn else { throw K708Error("no se pudo crear el lienzo") }
        rgb = stride(from: 0, to: rgba.count, by: 4).flatMap { rgba[$0..<($0 + 3)] }
    }

    /// RGB565 con el byte alto primero, más ceros hasta 65.536 bytes.
    public func encoded() -> [UInt8] {
        var out = [UInt8](repeating: 0, count: Self.uploadBytes)
        for p in 0..<(Self.width * Self.height) {
            let r = rgb[p * 3], g = rgb[p * 3 + 1], b = rgb[p * 3 + 2]
            out[p * 2] = (r & 0xF8) | (g >> 5)
            out[p * 2 + 1] = ((g & 0x1C) << 3) | (b >> 3)
        }
        return out
    }

    /// Inverso de `encoded()`: muestra lo que quedaría tras perder color en RGB565.
    public init(encoded e: [UInt8]) throws {
        guard e.count == Self.uploadBytes else { throw K708Error("se esperaban \(Self.uploadBytes) bytes") }
        rgb = stride(from: 0, to: Self.pixelBytes, by: 2).flatMap { i -> [UInt8] in
            let r = e[i] >> 3, g = (e[i] & 7) << 3 | e[i + 1] >> 5, b = e[i + 1] & 0x1F
            return [r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2]
        }
    }

    /// Imagen asimétrica para la primera prueba: delata giros, espejos, canales cambiados y recortes.
    public static func testPattern() -> ScreenImage {
        var i = ScreenImage(red: 32, green: 32, blue: 32)
        // Marco blanco de 1 px: si falta un lado, la geometría no es 240x135.
        i.fill(x: 0..<width, y: 0..<1, 255, 255, 255)
        i.fill(x: 0..<width, y: (height - 1)..<height, 255, 255, 255)
        i.fill(x: 0..<1, y: 0..<height, 255, 255, 255)
        i.fill(x: (width - 1)..<width, y: 0..<height, 255, 255, 255)
        // Esquinas: rojo, verde / azul, amarillo.
        i.fill(x: 4..<34, y: 4..<34, 255, 0, 0)
        i.fill(x: 206..<236, y: 4..<34, 0, 255, 0)
        i.fill(x: 4..<34, y: 101..<131, 0, 0, 255)
        i.fill(x: 206..<236, y: 101..<131, 255, 255, 0)
        // Una "F" blanca en el centro.
        i.fill(x: 100..<112, y: 30..<105, 255, 255, 255)
        i.fill(x: 100..<145, y: 30..<42, 255, 255, 255)
        i.fill(x: 100..<135, y: 60..<72, 255, 255, 255)
        return i
    }

    public func cgImage() throws -> CGImage {
        guard let provider = CGDataProvider(data: Data(rgb) as CFData),
              let image = CGImage(width: Self.width, height: Self.height, bitsPerComponent: 8, bitsPerPixel: 24,
                                  bytesPerRow: Self.width * 3, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            throw K708Error("no se pudo crear la imagen")
        }
        return image
    }

    public func writePNG(to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw K708Error("no se pudo crear \(url.path)")
        }
        CGImageDestinationAddImage(dest, try cgImage(), nil)
        guard CGImageDestinationFinalize(dest) else { throw K708Error("no se pudo escribir \(url.path)") }
    }
}
