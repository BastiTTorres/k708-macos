// Dibuja el icono de la app. Uso: swift App/icono.swift salida.png
import AppKit

let size = 1024
let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func colour(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}
func fill(_ r: CGRect, _ radius: CGFloat, _ hex: UInt32) {
    c.addPath(rounded(r, radius)); c.setFillColor(colour(hex)); c.fillPath()
}
func gradient(_ path: CGPath, _ top: UInt32, _ bottom: UInt32) {
    let box = path.boundingBox
    c.saveGState()
    c.addPath(path); c.clip()
    let g = CGGradient(colorsSpace: nil, colors: [colour(top), colour(bottom)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: box.maxY), end: CGPoint(x: 0, y: box.minY), options: [])
    c.restoreGState()
}

// Base con la forma y el margen habituales de los iconos de macOS.
gradient(rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185), 0x3B2F7A, 0x15152B)

// Pantalla: un atardecer, la parte protagonista.
let screen = CGRect(x: 212, y: 452, width: 600, height: 338)
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -12), blur: 40, color: colour(0x000000, 0.5))
fill(screen.insetBy(dx: -22, dy: -22), 52, 0x0B0B14)
c.restoreGState()
gradient(rounded(screen, 32), 0x6A4BD8, 0xFF9A6B)
c.saveGState()
c.addPath(rounded(screen, 32)); c.clip()
c.setFillColor(colour(0xFFE9B8)); c.fillEllipse(in: CGRect(x: 530, y: 560, width: 130, height: 130))
for (points, hex) in [([(180, 440), (390, 690), (600, 440)], 0x4A3796), ([(430, 440), (650, 610), (860, 440)], 0x2D2266)] as [([(Int, Int)], UInt32)] {
    c.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) }); c.setFillColor(colour(hex)); c.fillPath()
}
c.restoreGState()

// Dos filas de teclas y la perilla.
for row in 0..<2 {
    for key in 0..<5 where !(row == 0 && key == 4) {
        fill(CGRect(x: 190 + key * 132, y: 300 - row * 126, width: 112, height: 106), 26, row == 1 && key == 2 ? 0xFF9A6B : 0xE9E7F5)
    }
}
c.setFillColor(colour(0xFF9A6B)); c.fillEllipse(in: CGRect(x: 718, y: 297, width: 112, height: 112))
c.setFillColor(colour(0x15152B)); c.fillEllipse(in: CGRect(x: 766, y: 372, width: 16, height: 16))

let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(out, c.makeImage()!, nil)
precondition(CGImageDestinationFinalize(out))
