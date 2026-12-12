import AppKit
import CoreText
import Foundation

// Регистрируем встроенный шрифт, чтобы нарисовать букву тем же начертанием.
let fontURL = URL(fileURLWithPath: CommandLine.arguments[1])
var err: Unmanaged<CFError>?
CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, &err)

let size = 1024
guard let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8,
    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { exit(1) }

// Фон: тёплый тёмный градиент, скруглённый квадрат («macOS»-стиль).
let rect = CGRect(x: 0, y: 0, width: size, height: size)
let inset = CGFloat(size) * 0.055
let plate = rect.insetBy(dx: inset, dy: inset)
let path = CGPath(roundedRect: plate, cornerWidth: CGFloat(size) * 0.22, cornerHeight: CGFloat(size) * 0.22, transform: nil)
context.addPath(path)
context.clip()

let colors = [
    NSColor(calibratedRed: 0.16, green: 0.14, blue: 0.12, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.07, green: 0.06, blue: 0.06, alpha: 1).cgColor
] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])

// Буква «Б» — жёлтая, с мягкой тенью.
let font = CTFontCreateWithName("Comfortaa-Bold" as CFString, CGFloat(size) * 0.62, nil)
let text = "Б" as CFString
let attributes: [NSAttributedString.Key: Any] = [
    .init(kCTFontAttributeName as String): font,
    .init(kCTForegroundColorAttributeName as String): NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.18, alpha: 1)
]
let attributed = NSAttributedString(string: "Б", attributes: attributes)
let line = CTLineCreateWithAttributedString(attributed)
let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
context.saveGState()
context.translateBy(x: (CGFloat(size) - bounds.width) / 2 - bounds.minX, y: (CGFloat(size) - bounds.height) / 2 - bounds.minY)
context.setShadow(offset: CGSize(width: 0, height: -CGFloat(size) * 0.012), blur: CGFloat(size) * 0.03, color: NSColor.black.withAlphaComponent(0.45).cgColor)
CTLineDraw(line, context)
context.restoreGState()

// Тонкая рамка внутри скругления.
context.saveGState()
context.addPath(path)
context.setStrokeColor(NSColor.white.withAlphaComponent(0.10).cgColor)
context.setLineWidth(CGFloat(size) * 0.012)
context.strokePath()
context.restoreGState()

guard let image = context.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)
let data = rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
print("ok")
