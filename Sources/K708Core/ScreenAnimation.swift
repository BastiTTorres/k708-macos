import Foundation
import ImageIO

/// Uno o más frames con el mismo intervalo. Una imagen estática es una animación de un frame.
public struct ScreenAnimation: Equatable, Sendable {
    /// El teclado declaraba 59 frames con su animación original. Dice admitir más, pero no está comprobado.
    public static let maxFrames = 59

    public private(set) var frames: [ScreenImage]
    /// Milisegundos por frame. El teclado usa uno solo para toda la animación.
    public private(set) var interval: Int

    public init(frames: [ScreenImage], interval: Int = 100) throws {
        guard (1...Self.maxFrames).contains(frames.count) else {
            throw K708Error("\(frames.count) frames; se admiten de 1 a \(Self.maxFrames)")
        }
        guard (20...5_000).contains(interval) else { throw K708Error("intervalo de \(interval) ms fuera de 20–5000") }
        self.frames = frames
        self.interval = interval
    }

    /// Lee una imagen o un GIF. Si sobran frames toma una muestra uniforme y alarga el intervalo para
    /// conservar la duración total.
    /// Sin `background`, el fondo es negro, o con `trim` el color de la esquina si es opaca.
    public init(contentsOf url: URL, fit: ScreenImage.Fit, background: ScreenImage.Colour? = nil,
                limit: Int = maxFrames) throws {
        guard (1...Self.maxFrames).contains(limit) else { throw K708Error("el máximo de frames va de 1 a \(Self.maxFrames)") }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw K708Error("no se pudo leer \(url.path)")
        }
        let total = CGImageSourceGetCount(source)
        guard total > 1, CGImageSourceGetType(source) as String? == "com.compuserve.gif" else {
            try self.init(frames: Self.render([ScreenImage.cgImage(contentsOf: url)], fit, background))
            return
        }
        let duration = (0..<total).reduce(0.0) { $0 + Self.delay(source, $1) }
        let count = min(total, limit)
        let images = try (0..<count).map { i -> CGImage in
            guard let image = CGImageSourceCreateImageAtIndex(source, i * total / count, nil) else {
                throw K708Error("no se pudo leer el frame \(i * total / count)")
            }
            // Un GIF minúsculo puede declarar 65.535 x 65.535 y agotar la memoria al recortarlo.
            guard image.width <= 4096, image.height <= 4096 else {
                throw K708Error("GIF de \(image.width)x\(image.height); se admite hasta 4096x4096")
            }
            return image
        }
        try self.init(frames: Self.render(images, fit, background), interval: min(5_000, max(20, Int((duration * 1000 / Double(count)).rounded()))))
    }

    private static func render(_ images: [CGImage], _ fit: ScreenImage.Fit,
                               _ background: ScreenImage.Colour?) throws -> [ScreenImage] {
        let content = fit == .trim ? try contentArea(images) : nil
        return try images.map {
            try ScreenImage($0, fit: fit, background: background ?? content?.corner ?? .black, content: content?.area)
        }
    }

    /// Zona que en algún frame difiere de la esquina superior izquierda del primero, con un pequeño margen.
    private static func contentArea(_ images: [CGImage]) throws -> (area: CGRect, corner: ScreenImage.Colour?) {
        let w = images[0].width, h = images[0].height
        guard images.allSatisfy({ $0.width == w && $0.height == h }) else { throw K708Error("frames de distinto tamaño") }
        var corner: [UInt8] = []
        var (x0, y0, x1, y1) = (w, h, -1, -1)
        for image in images {
            var p = [UInt8](repeating: 0, count: w * h * 4)
            let drawn = p.withUnsafeMutableBytes { b -> Bool in
                guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard drawn else { throw K708Error("no se pudo crear el lienzo") }
            if corner.isEmpty { corner = Array(p[0..<4]) }
            for y in 0..<h {
                for x in 0..<w {
                    let i = (y * w + x) * 4
                    guard (0..<4).contains(where: { abs(Int(p[i + $0]) - Int(corner[$0])) > 40 }) else { continue }
                    x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                }
            }
        }
        let opaque = corner[3] == 255 ? ScreenImage.Colour(red: corner[0], green: corner[1], blue: corner[2]) : nil
        guard x1 >= 0 else { return (CGRect(x: 0, y: 0, width: w, height: h), opaque) }
        let margin = CGFloat(max(x1 - x0, y1 - y0)) * 0.03
        return (CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1).insetBy(dx: -margin, dy: -margin), opaque)
    }

    private static func delay(_ source: CGImageSource, _ index: Int) -> Double {
        let all = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = all?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let value = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? 0
        return value < 0.02 ? 0.1 : value    // mismo criterio que los navegadores
    }

    /// Los frames van seguidos, cada uno con su relleno hasta 65.536 bytes.
    public func encoded() -> [UInt8] { frames.flatMap { $0.encoded() } }

    /// Lo que quedaría tras perder color en RGB565.
    public func asDisplayed() throws -> ScreenAnimation {
        try ScreenAnimation(frames: frames.map { try ScreenImage(encoded: $0.encoded()) }, interval: interval)
    }

    public func write(to url: URL) throws {
        if frames.count == 1 { return try frames[0].writePNG(to: url) }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, frames.count, nil) else {
            throw K708Error("no se pudo crear \(url.path)")
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: Double(interval) / 1000]] as CFDictionary
        for frame in frames { CGImageDestinationAddImage(dest, try frame.cgImage(), delay) }
        guard CGImageDestinationFinalize(dest) else { throw K708Error("no se pudo escribir \(url.path)") }
    }

    /// Ocho frames distinguibles: un bloque recorre la pantalla y abajo se enciende un cuadro por frame.
    /// Delata orden incorrecto, frames perdidos, desplazamientos y ritmo equivocado.
    public static func testPattern() throws -> ScreenAnimation {
        let colours: [(UInt8, UInt8, UInt8)] = [(255, 0, 0), (255, 128, 0), (255, 255, 0), (0, 255, 0),
                                                (0, 255, 255), (0, 96, 255), (160, 0, 255), (255, 0, 160)]
        let frames = colours.enumerated().map { i, c -> ScreenImage in
            var f = ScreenImage(red: 24, green: 24, blue: 32)
            f.fill(x: 0..<240, y: 0..<1, 255, 255, 255)
            f.fill(x: 0..<240, y: 134..<135, 255, 255, 255)
            f.fill(x: 0..<1, y: 0..<135, 255, 255, 255)
            f.fill(x: 239..<240, y: 0..<135, 255, 255, 255)
            f.fill(x: (8 + i * 26)..<(50 + i * 26), y: 30..<72, c.0, c.1, c.2)
            for k in 0..<8 {
                let on = k <= i
                f.fill(x: (12 + k * 28)..<(32 + k * 28), y: 100..<120, on ? 255 : 64, on ? 255 : 64, on ? 255 : 64)
            }
            return f
        }
        return try ScreenAnimation(frames: frames, interval: 400)
    }
}
