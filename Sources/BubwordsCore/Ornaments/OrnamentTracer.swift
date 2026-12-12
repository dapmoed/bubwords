import Foundation
import CoreGraphics
import AppKit

/// Источник орнамента: векторный SVG или готовая растровая картинка.
///
/// `CGImage` — иммутабельный объект Core Graphics, безопасный для чтения
/// из нескольких потоков, поэтому проверку компилятора на `Sendable`
/// отключаем явно (`@unchecked Sendable`).
public enum OrnamentSource: @unchecked Sendable {
    /// Содержимое файла SVG.
    case svg(Data)
    /// Растровое изображение.
    case raster(CGImage)
}

/// Параметры трассировки орнамента.
public struct TraceOptions: Sendable, Equatable {
    /// Размер пикселя растра в миллиметрах.
    public var pixelSizeMM: Double
    /// Максимальное число пикселей по большей стороне растра.
    public var maxPixels: Int
    /// Порог маски: доля непрозрачности (или обратной яркости), выше которой пиксель считается фигурой.
    public var threshold: Double
    /// Допуск упрощения Дугласа — Пекера, мм.
    public var simplifyMM: Double
    /// Контуры меньше этой площади отбрасываются, мм².
    public var minAreaMM2: Double

    public init(
        pixelSizeMM: Double = 0.1,
        maxPixels: Int = 2048,
        threshold: Double = 0.5,
        simplifyMM: Double = 0.04,
        minAreaMM2: Double = 0.3
    ) {
        self.pixelSizeMM = pixelSizeMM
        self.maxPixels = maxPixels
        self.threshold = threshold
        self.simplifyMM = simplifyMM
        self.minAreaMM2 = minAreaMM2
    }
}

/// Ошибки трассировки орнамента.
public enum TraceError: Error, Equatable {
    /// Источник не удалось прочитать как изображение.
    case unreadableImage
    /// После трассировки не осталось ни одного контура.
    case emptyResult
}

/// Трассирует орнамент из SVG или растровой картинки в контуры.
///
/// Растр строится с шагом `pixelSizeMM` миллиметров на пиксель (по большей
/// стороне не больше `maxPixels` пикселей, тогда шаг пересчитывается). Маска
/// берётся из альфа-канала, а если его нет — из обратной яркости. Контуры
/// ищутся методом marching squares с линейной интерполяцией по порогу,
/// затем упрощаются, фильтруются по площади и центрируются.
public func traceOrnament(
    _ source: OrnamentSource,
    options: TraceOptions = TraceOptions()
) throws -> OrnamentShape {
    let raster = try Raster.make(source: source, options: options)
    let loops = marchingSquares(
        mask: raster.mask,
        width: raster.width,
        height: raster.height,
        threshold: options.threshold
    )

    var contours: [[Vec2]] = []
    for loop in loops {
        let millimeters = loop.map { point in
            Vec2(
                x: point.x * raster.stepMM,
                y: (Double(raster.height) - point.y) * raster.stepMM
            )
        }
        let simplified = simplifyClosedLoop(millimeters, toleranceMM: options.simplifyMM)
        guard simplified.count >= 3 else { continue }
        guard abs(OrnamentShape.signedArea(simplified)) >= options.minAreaMM2 else { continue }
        contours.append(simplified)
    }

    guard !contours.isEmpty else { throw TraceError.emptyResult }

    // Центрируем фигуру: начало координат — в центре габаритов.
    let rawBounds = ornamentBounds(of: contours)
    let rawCenter = rawBounds.center
    let centered = contours.map { contour in
        contour.map { point in
            Vec2(x: point.x - rawCenter.x, y: point.y - rawCenter.y)
        }
    }

    return OrnamentShape(contours: centered, bounds: ornamentBounds(of: centered))
}

// MARK: - Растр

/// Растр с маской фигуры и шагом пикселя в миллиметрах.
private struct Raster {
    /// Маска: 1 — фигура, 0 — фон. Значения лежат в диапазоне 0…1.
    var mask: [Double]
    var width: Int
    var height: Int
    /// Миллиметров на один пиксель растра.
    var stepMM: Double

    /// Строит растр по источнику орнамента.
    static func make(source: OrnamentSource, options: TraceOptions) throws -> Raster {
        switch source {
        case .svg(let data):
            return try makeFromSVG(data: data, options: options)
        case .raster(let image):
            return try makeFromImage(image, options: options)
        }
    }

    /// SVG растеризуется через AppKit: один пользовательский единица — миллиметр.
    private static func makeFromSVG(data: Data, options: TraceOptions) throws -> Raster {
        guard let image = NSImage(data: data) else { throw TraceError.unreadableImage }
        let size = image.size
        guard size.width > 0, size.height > 0 else { throw TraceError.unreadableImage }

        let step = options.pixelSizeMM
        guard step > 0 else { throw TraceError.unreadableImage }
        let rawWidth = Int((size.width / step).rounded(.up))
        let rawHeight = Int((size.height / step).rounded(.up))
        let longest = max(rawWidth, rawHeight)
        let limit = max(1, options.maxPixels)
        let factor = longest > limit ? Double(limit) / Double(longest) : 1
        let width = max(1, Int((Double(rawWidth) * factor).rounded()))
        let height = max(1, Int((Double(rawHeight) * factor).rounded()))
        let effectiveStep = step / factor

        guard let context = makeContext(width: width, height: height) else {
            throw TraceError.unreadableImage
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()

        return try read(context: context, width: width, height: height, stepMM: effectiveStep, usesAlpha: true)
    }

    /// Растровая картинка: физический размер считаем по шагу `pixelSizeMM`.
    private static func makeFromImage(_ image: CGImage, options: TraceOptions) throws -> Raster {
        let sourceWidth = image.width
        let sourceHeight = image.height
        guard sourceWidth > 0, sourceHeight > 0 else { throw TraceError.unreadableImage }
        guard options.pixelSizeMM > 0 else { throw TraceError.unreadableImage }

        let limit = max(1, options.maxPixels)
        let longest = max(sourceWidth, sourceHeight)
        let factor = longest > limit ? Double(limit) / Double(longest) : 1
        let width = max(1, Int((Double(sourceWidth) * factor).rounded()))
        let height = max(1, Int((Double(sourceHeight) * factor).rounded()))
        let effectiveStep = options.pixelSizeMM / factor

        guard let context = makeContext(width: width, height: height) else {
            throw TraceError.unreadableImage
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        return try read(
            context: context,
            width: width,
            height: height,
            stepMM: effectiveStep,
            usesAlpha: hasAlpha(image.alphaInfo)
        )
    }

    /// Контекст RGBA с прозрачным фоном.
    private static func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    /// Читает маску из растра: альфа-канал либо обратная яркость.
    private static func read(
        context: CGContext,
        width: Int,
        height: Int,
        stepMM: Double,
        usesAlpha: Bool
    ) throws -> Raster {
        guard let data = context.data else { throw TraceError.unreadableImage }
        let bytesPerRow = context.bytesPerRow
        let buffer = data.bindMemory(to: UInt8.self, capacity: bytesPerRow * height)

        var mask = [Double](repeating: 0, count: width * height)
        for row in 0..<height {
            let rowStart = row * bytesPerRow
            for column in 0..<width {
                let offset = rowStart + column * 4
                let alpha = Double(buffer[offset + 3]) / 255
                if usesAlpha {
                    mask[row * width + column] = alpha
                } else {
                    let red = Double(buffer[offset])
                    let green = Double(buffer[offset + 1])
                    let blue = Double(buffer[offset + 2])
                    let luminance = (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255
                    mask[row * width + column] = 1 - luminance
                }
            }
        }

        return Raster(mask: mask, width: width, height: height, stepMM: stepMM)
    }

    /// Есть ли в картинке альфа-канал.
    private static func hasAlpha(_ info: CGImageAlphaInfo) -> Bool {
        switch info {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        default:
            return true
        }
    }
}

// MARK: - Marching squares

/// Ключ ребра сетки: 0 — горизонтальное (строка, столбец), 1 — вертикальное (столбец, строка).
private struct EdgeKey: Hashable {
    var kind: Int
    var first: Int
    var second: Int
}

/// Отрезок контура между двумя рёбрами сетки.
private struct Segment {
    var start: (key: EdgeKey, point: CGPoint)
    var end: (key: EdgeKey, point: CGPoint)
}

/// Контуры маски методом marching squares.
///
/// Значения маски берутся в центрах пикселей, пересечение порога ищется
/// линейной интерполяцией. Седловые случаи разрешаются по значению в центре
/// ячейки, поэтому петли не самопересекаются. Координаты — в пикселях,
/// Y вниз.
private func marchingSquares(
    mask: [Double],
    width: Int,
    height: Int,
    threshold: Double
) -> [[CGPoint]] {
    func node(_ column: Int, _ row: Int) -> Double {
        guard column >= 0, column < width, row >= 0, row < height else { return 0 }
        return mask[row * width + column]
    }

    func position(_ column: Int, _ row: Int) -> CGPoint {
        CGPoint(x: Double(column) + 0.5, y: Double(row) + 0.5)
    }

    func interpolate(_ a: CGPoint, _ valueA: Double, _ b: CGPoint, _ valueB: Double) -> CGPoint {
        let delta = valueB - valueA
        let t = delta == 0 ? 0.5 : min(1, max(0, (threshold - valueA) / delta))
        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    var segments: [Segment] = []

    for row in -1..<height {
        for column in -1..<width {
            let topLeft = node(column, row)
            let topRight = node(column + 1, row)
            let bottomRight = node(column + 1, row + 1)
            let bottomLeft = node(column, row + 1)

            var code = 0
            if topLeft >= threshold { code |= 8 }
            if topRight >= threshold { code |= 4 }
            if bottomRight >= threshold { code |= 2 }
            if bottomLeft >= threshold { code |= 1 }
            guard code != 0, code != 15 else { continue }

            let topPoint = interpolate(position(column, row), topLeft, position(column + 1, row), topRight)
            let bottomPoint = interpolate(
                position(column, row + 1), bottomLeft,
                position(column + 1, row + 1), bottomRight
            )
            let leftPoint = interpolate(position(column, row), topLeft, position(column, row + 1), bottomLeft)
            let rightPoint = interpolate(
                position(column + 1, row), topRight,
                position(column + 1, row + 1), bottomRight
            )

            let top = EdgeKey(kind: 0, first: row, second: column)
            let bottom = EdgeKey(kind: 0, first: row + 1, second: column)
            let left = EdgeKey(kind: 1, first: column, second: row)
            let right = EdgeKey(kind: 1, first: column + 1, second: row)

            switch code {
            case 1:
                segments.append(Segment(start: (left, leftPoint), end: (bottom, bottomPoint)))
            case 2:
                segments.append(Segment(start: (bottom, bottomPoint), end: (right, rightPoint)))
            case 3:
                segments.append(Segment(start: (left, leftPoint), end: (right, rightPoint)))
            case 4:
                segments.append(Segment(start: (top, topPoint), end: (right, rightPoint)))
            case 5:
                // Седловой случай: решаем по значению в центре ячейки.
                let center = (topLeft + topRight + bottomRight + bottomLeft) / 4
                if center >= threshold {
                    segments.append(Segment(start: (top, topPoint), end: (left, leftPoint)))
                    segments.append(Segment(start: (bottom, bottomPoint), end: (right, rightPoint)))
                } else {
                    segments.append(Segment(start: (top, topPoint), end: (right, rightPoint)))
                    segments.append(Segment(start: (left, leftPoint), end: (bottom, bottomPoint)))
                }
            case 6:
                segments.append(Segment(start: (top, topPoint), end: (bottom, bottomPoint)))
            case 7:
                segments.append(Segment(start: (top, topPoint), end: (left, leftPoint)))
            case 8:
                segments.append(Segment(start: (left, leftPoint), end: (top, topPoint)))
            case 9:
                segments.append(Segment(start: (top, topPoint), end: (bottom, bottomPoint)))
            case 10:
                let center = (topLeft + topRight + bottomRight + bottomLeft) / 4
                if center >= threshold {
                    segments.append(Segment(start: (top, topPoint), end: (right, rightPoint)))
                    segments.append(Segment(start: (left, leftPoint), end: (bottom, bottomPoint)))
                } else {
                    segments.append(Segment(start: (top, topPoint), end: (left, leftPoint)))
                    segments.append(Segment(start: (bottom, bottomPoint), end: (right, rightPoint)))
                }
            case 11:
                segments.append(Segment(start: (top, topPoint), end: (right, rightPoint)))
            case 12:
                segments.append(Segment(start: (left, leftPoint), end: (right, rightPoint)))
            case 13:
                segments.append(Segment(start: (bottom, bottomPoint), end: (right, rightPoint)))
            case 14:
                segments.append(Segment(start: (bottom, bottomPoint), end: (left, leftPoint)))
            default:
                break
            }
        }
    }

    return linkSegments(segments)
}

/// Соединяет отрезки в замкнутые петли.
private func linkSegments(_ segments: [Segment]) -> [[CGPoint]] {
    var byEdge: [EdgeKey: [Int]] = [:]
    for (index, segment) in segments.enumerated() {
        byEdge[segment.start.key, default: []].append(index)
        byEdge[segment.end.key, default: []].append(index)
    }

    var used = Set<Int>()
    var loops: [[CGPoint]] = []

    for start in segments.indices where !used.contains(start) {
        let first = segments[start]
        var loop: [CGPoint] = [first.start.point, first.end.point]
        used.insert(start)
        var exitKey = first.end.key
        var closed = false

        while true {
            guard let candidates = byEdge[exitKey],
                  let next = candidates.first(where: { !used.contains($0) }) else { break }
            used.insert(next)
            let segment = segments[next]
            let far = segment.start.key == exitKey ? segment.end : segment.start
            loop.append(far.point)
            exitKey = far.key
            if exitKey == first.start.key {
                closed = true
                break
            }
        }

        if closed {
            // Последняя точка совпадает с первой — дубликат убираем.
            if let head = loop.first, let tail = loop.last, head == tail {
                loop.removeLast()
            }
        } else if let head = loop.first {
            // Фигура упёрлась в край растра: замыкаем контур вручную.
            loop.append(head)
        }
        loops.append(loop)
    }

    return loops
}

// MARK: - Упрощение

/// Упрощение замкнутого контура алгоритмом Дугласа — Пекера.
///
/// Кольцо размыкается в двух местах: в первой точке и в самой далёкой от неё.
private func simplifyClosedLoop(_ points: [Vec2], toleranceMM: Double) -> [Vec2] {
    guard points.count > 3, toleranceMM > 0 else { return points }

    var farthest = 0
    var best = -1.0
    for index in points.indices {
        let distance = abs(distance(points[0], points[index]))
        if distance > best {
            best = distance
            farthest = index
        }
    }

    let head = Array(points[0...farthest])
    let tail = Array(points[farthest...]) + [points[0]]
    let simplifiedHead = douglasPeucker(head, toleranceMM)
    let simplifiedTail = douglasPeucker(tail, toleranceMM)

    var result = simplifiedHead
    if simplifiedTail.count > 2 {
        result.append(contentsOf: simplifiedTail[1..<(simplifiedTail.count - 1)])
    }
    return result
}

/// Упрощение открытой ломаной алгоритмом Дугласа — Пекера.
private func douglasPeucker(_ points: [Vec2], _ tolerance: Double) -> [Vec2] {
    guard points.count > 2 else { return points }

    var maxDistance = 0.0
    var index = 0
    let start = points[0]
    let end = points[points.count - 1]
    for candidate in 1..<(points.count - 1) {
        let value = perpendicularDistance(points[candidate], start, end)
        if value > maxDistance {
            maxDistance = value
            index = candidate
        }
    }

    if maxDistance > tolerance {
        let left = douglasPeucker(Array(points[0...index]), tolerance)
        let right = douglasPeucker(Array(points[index...]), tolerance)
        return left.dropLast() + right
    }
    return [start, end]
}

/// Расстояние от точки до отрезка.
private func perpendicularDistance(_ point: Vec2, _ start: Vec2, _ end: Vec2) -> Double {
    let dx = end.x - start.x
    let dy = end.y - start.y
    let length = dx * dx + dy * dy
    if length < 1e-12 {
        return distance(point, start)
    }
    let t = min(1, max(0, ((point.x - start.x) * dx + (point.y - start.y) * dy) / length))
    let projection = Vec2(x: start.x + t * dx, y: start.y + t * dy)
    return distance(point, projection)
}

/// Расстояние между точками.
private func distance(_ a: Vec2, _ b: Vec2) -> Double {
    let dx = a.x - b.x
    let dy = a.y - b.y
    return (dx * dx + dy * dy).squareRoot()
}
