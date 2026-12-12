import Foundation
import CoreGraphics
import CoreText

/// Контур глифа в миллиметрах: базовая линия y = 0, начало координат — начало глифа.
public struct GlyphOutline: Sendable, Equatable {
    public let contours: [[Vec2]]
    public let bounds: Rect2

    public init(contours: [[Vec2]], bounds: Rect2) {
        self.contours = contours
        self.bounds = bounds
    }
}

/// Глиф раскладки вместе с его позицией.
public struct ShapedGlyph: Sendable, Equatable {
    public let character: Character
    public let glyph: CGGlyph
    public let origin: Vec2

    public init(character: Character, glyph: CGGlyph, origin: Vec2) {
        self.character = character
        self.glyph = glyph
        self.origin = origin
    }
}

/// Контур глифа в миллиметрах.
///
/// Масштаб: `capHeightMM / CTFontGetCapHeight(font)`. Кривые разбиваются
/// адаптивно, пока расстояние от контрольных точек до хорды не станет меньше
/// `chordToleranceMM`.
public func glyphOutline(
    glyph: CGGlyph,
    font: FontRef,
    capHeightMM: Double,
    chordToleranceMM: Double = 0.02
) throws -> GlyphOutline {
    let ctFont = try resolveCTFont(font)
    let scale = try scaleFactor(capHeightMM: capHeightMM, font: ctFont)

    guard let path = CTFontCreatePathForGlyph(ctFont, glyph, nil) else {
        return GlyphOutline(contours: [], bounds: Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 0, y: 0)))
    }

    let collector = PathCollector(scale: scale, toleranceMM: chordToleranceMM)
    collect(path: path, into: collector)
    let contours = collector.contours

    guard !contours.isEmpty else {
        return GlyphOutline(contours: [], bounds: Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 0, y: 0)))
    }

    var minimum = Vec2(x: .infinity, y: .infinity)
    var maximum = Vec2(x: -.infinity, y: -.infinity)
    for contour in contours {
        for point in contour {
            minimum.x = min(minimum.x, point.x)
            minimum.y = min(minimum.y, point.y)
            maximum.x = max(maximum.x, point.x)
            maximum.y = max(maximum.y, point.y)
        }
    }

    return GlyphOutline(contours: contours, bounds: Rect2(min: minimum, max: maximum))
}

/// Раскладка текста по шрифту: кернинг и кириллица работают без ручных таблиц.
///
/// Шрифт должен содержать все символы текста: иначе бросается
/// `FontError.glyphUnavailable`.
public func shape(
    text: String,
    font: FontRef,
    capHeightMM: Double,
    letterSpacingMM: Double = 0
) throws -> [ShapedGlyph] {
    let ctFont = try resolveCTFont(font)
    let scale = try scaleFactor(capHeightMM: capHeightMM, font: ctFont)

    // Проверяем покрытие: символы без глифа в шрифте — ошибка, а не замена
    // глифом другого шрифта.
    for character in text {
        guard let glyph = glyphIndex(of: character, in: ctFont), glyph != 0 else {
            throw FontError.glyphUnavailable(character)
        }
    }

    let attributed = NSAttributedString(
        string: text,
        attributes: [NSAttributedString.Key(kCTFontAttributeName as String): ctFont]
    )
    let line = CTLineCreateWithAttributedString(attributed)

    // Смещение каждого символа в UTF-16 внутри текста.
    var charactersByOffset: [Int: Character] = [:]
    var offset = 0
    for character in text {
        charactersByOffset[offset] = character
        offset += String(character).utf16.count
    }

    let runs = CTLineGetGlyphRuns(line)
    let runCount = CFArrayGetCount(runs)

    var result: [ShapedGlyph] = []
    var spacing = 0.0
    var isFirstGlyph = true

    for runIndex in 0..<runCount {
        guard let runPointer = CFArrayGetValueAtIndex(runs, runIndex) else { continue }
        let run = unsafeBitCast(runPointer, to: CTRun.self)
        let glyphCount = CTRunGetGlyphCount(run)
        guard glyphCount > 0 else { continue }

        var glyphs = [CGGlyph](repeating: 0, count: glyphCount)
        CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)

        // Позиции глифов отсчитываются от начала строки.
        var positions = [CGPoint](repeating: .zero, count: glyphCount)
        CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)

        var stringIndices = [CFIndex](repeating: 0, count: glyphCount)
        CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &stringIndices)

        let stringOffset = CTRunGetStringRange(run).location

        for index in 0..<glyphCount {
            let character = charactersByOffset[stringOffset + Int(stringIndices[index])] ?? " "
            let glyph = glyphs[index]

            if !isFirstGlyph {
                spacing += letterSpacingMM
            }
            isFirstGlyph = false

            let position = positions[index]
            let origin = Vec2(
                x: position.x * scale + spacing,
                y: position.y * scale
            )
            result.append(ShapedGlyph(character: character, glyph: glyph, origin: origin))
        }
    }

    return result
}

// MARK: - Внутренние помощники

/// Шрифт CoreText для ссылки: приоритет у файла шрифта, затем PostScript-имя.
func resolveCTFont(_ ref: FontRef) throws -> CTFont {
    if let url = ref.fileURL, let font = ctFont(fromFileAt: url) {
        return font
    }
    let font = CTFontCreateWithName(ref.postScriptName as CFString, 1000, nil)
    guard nameMatches(font, ref.postScriptName) else {
        throw FontError.fontNotFound(ref.postScriptName)
    }
    return font
}

/// Совпадает ли запрошенное имя с именем найденного шрифта.
///
/// CoreText подставляет запасной шрифт вместо неизвестного имени, поэтому
/// проверяем имя результата: PostScript-имя или имя семейства.
func nameMatches(_ font: CTFont, _ name: String) -> Bool {
    let postScript = (CTFontCopyPostScriptName(font) as String?) ?? ""
    if postScript.caseInsensitiveCompare(name) == .orderedSame { return true }
    let family = (CTFontCopyFamilyName(font) as String?) ?? ""
    return family.caseInsensitiveCompare(name) == .orderedSame
}

/// CoreText-шрифт по файлу шрифта.
func ctFont(fromFileAt url: URL) -> CTFont? {
    guard let array = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) else { return nil }
    let count = CFArrayGetCount(array)
    guard count > 0, let pointer = CFArrayGetValueAtIndex(array, 0) else { return nil }
    let descriptor = unsafeBitCast(pointer, to: CTFontDescriptor.self)
    return CTFontCreateWithFontDescriptor(descriptor, 1000, nil)
}

/// Индекс глифа символа в шрифте (nil — символа нет в шрифте).
func glyphIndex(of character: Character, in font: CTFont) -> CGGlyph? {
    var utf16 = Array(String(character).utf16)
    var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
    let found = CTFontGetGlyphsForCharacters(font, &utf16, &glyphs, utf16.count)
    guard found else { return nil }
    return glyphs[0]
}

/// Миллиметров на единицу шрифта: высота заглавных ровно `capHeightMM`.
func scaleFactor(capHeightMM: Double, font: CTFont) throws -> Double {
    let capHeight = CTFontGetCapHeight(font)
    guard capHeight > 0 else {
        throw FontError.fontNotFound("Шрифт без высоты заглавных")
    }
    return capHeightMM / Double(capHeight)
}

/// Собирает контуры пути, разбивая кривые по допуску.
///
/// Точки накапливаются в единицах шрифта и переводятся в миллиметры при
/// закрытии контура.
private final class PathCollector {
    let scale: Double
    let toleranceMM: Double
    var contours: [[Vec2]] = []

    /// Текущий контур в единицах шрифта.
    private var current: [Vec2] = []

    init(scale: Double, toleranceMM: Double) {
        self.scale = scale
        self.toleranceMM = toleranceMM
    }

    func begin(at point: CGPoint) {
        finish()
        current = [Vec2(x: Double(point.x), y: Double(point.y))]
    }

    func line(to point: CGPoint) {
        current.append(Vec2(x: Double(point.x), y: Double(point.y)))
    }

    /// Квадратичная кривая (её выдаёт CoreText для шрифтов TrueType).
    func quad(control: CGPoint, end: CGPoint) {
        guard let start = current.last else { return }
        let p0 = start
        let c = Vec2(x: Double(control.x), y: Double(control.y))
        let p1 = Vec2(x: Double(end.x), y: Double(end.y))
        // Возведение квадратичной кривой к кубической.
        let c1 = Vec2(x: p0.x + 2.0 / 3.0 * (c.x - p0.x), y: p0.y + 2.0 / 3.0 * (c.y - p0.y))
        let c2 = Vec2(x: p1.x + 2.0 / 3.0 * (c.x - p1.x), y: p1.y + 2.0 / 3.0 * (c.y - p1.y))
        appendCurve(p0: p0, c1: c1, c2: c2, p3: p1)
    }

    /// Кубическая кривая Безье.
    func curve(control1: CGPoint, control2: CGPoint, end: CGPoint) {
        guard let start = current.last else { return }
        appendCurve(
            p0: start,
            c1: Vec2(x: Double(control1.x), y: Double(control1.y)),
            c2: Vec2(x: Double(control2.x), y: Double(control2.y)),
            p3: Vec2(x: Double(end.x), y: Double(end.y))
        )
    }

    private func appendCurve(p0: Vec2, c1: Vec2, c2: Vec2, p3: Vec2) {
        var points: [Vec2] = []
        flatten(
            p0: p0,
            c1: c1,
            c2: c2,
            p3: p3,
            tolerance: toleranceMM / scale,
            depth: 0,
            into: &points
        )
        current.append(contentsOf: points)
    }

    func finish() {
        // Замыкающая точка не дублируется: если контур пришёл к началу явно,
        // последняя точка отбрасывается.
        if current.count >= 2 {
            var contour = current
            if let first = contour.first, let last = contour.last,
               abs(first.x - last.x) < 1e-9, abs(first.y - last.y) < 1e-9 {
                contour.removeLast()
            }
            if contour.count >= 2 {
                contours.append(contour.map { Vec2(x: $0.x * scale, y: $0.y * scale) })
            }
        }
        current = []
    }

    /// Рекурсивное разбиение кубической кривой Безье: пока расстояние от
    /// контрольных точек до хорды больше допуска, кривая делится пополам.
    private func flatten(
        p0: Vec2,
        c1: Vec2,
        c2: Vec2,
        p3: Vec2,
        tolerance: Double,
        depth: Int,
        into points: inout [Vec2]
    ) {
        if depth >= 24 || isFlat(p0: p0, c1: c1, c2: c2, p3: p3, tolerance: tolerance) {
            points.append(p3)
            return
        }
        let (left, right) = split(p0: p0, c1: c1, c2: c2, p3: p3)
        flatten(p0: left.0, c1: left.1, c2: left.2, p3: left.3, tolerance: tolerance, depth: depth + 1, into: &points)
        flatten(p0: right.0, c1: right.1, c2: right.2, p3: right.3, tolerance: tolerance, depth: depth + 1, into: &points)
    }

    /// Расстояние контрольных точек до хорды (прямой через p0 и p3).
    private func isFlat(p0: Vec2, c1: Vec2, c2: Vec2, p3: Vec2, tolerance: Double) -> Bool {
        let dx = p3.x - p0.x
        let dy = p3.y - p0.y
        let length = (dx * dx + dy * dy).squareRoot()
        if length < 1e-12 {
            return max(distance(c1, p0), distance(c2, p0)) <= tolerance
        }
        let d1 = abs(dx * (c1.y - p0.y) - dy * (c1.x - p0.x)) / length
        let d2 = abs(dx * (c2.y - p0.y) - dy * (c2.x - p0.x)) / length
        return max(d1, d2) <= tolerance
    }

    private func distance(_ a: Vec2, _ b: Vec2) -> Double {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Разбиение кривой Безье в середине (de Casteljau).
    private func split(
        p0: Vec2,
        c1: Vec2,
        c2: Vec2,
        p3: Vec2
    ) -> (left: (Vec2, Vec2, Vec2, Vec2), right: (Vec2, Vec2, Vec2, Vec2)) {
        let mid01 = midpoint(p0, c1)
        let mid12 = midpoint(c1, c2)
        let mid23 = midpoint(c2, p3)
        let mid012 = midpoint(mid01, mid12)
        let mid123 = midpoint(mid12, mid23)
        let center = midpoint(mid012, mid123)
        return (
            (p0, mid01, mid012, center),
            (center, mid123, mid23, p3)
        )
    }

    private func midpoint(_ a: Vec2, _ b: Vec2) -> Vec2 {
        Vec2(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}

/// Обход элементов пути CoreText.
private func collect(path: CGPath, into collector: PathCollector) {
    path.applyWithBlock { elementPointer in
        let element = elementPointer.pointee
        let points = element.points
        switch element.type {
        case .moveToPoint:
            collector.begin(at: points[0])
        case .addLineToPoint:
            collector.line(to: points[0])
        case .addQuadCurveToPoint:
            collector.quad(control: points[0], end: points[1])
        case .addCurveToPoint:
            collector.curve(control1: points[0], control2: points[1], end: points[2])
        case .closeSubpath:
            collector.finish()
        @unknown default:
            break
        }
    }
    collector.finish()
}
