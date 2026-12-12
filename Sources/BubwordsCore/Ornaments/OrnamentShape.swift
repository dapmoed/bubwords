import Foundation

/// Контуры орнамента в миллиметрах.
///
/// Координаты: Y вверх, начало координат — центр фигуры. Контуры замкнуты,
/// замыкающая точка не дублируется.
public struct OrnamentShape: Sendable, Equatable {
    /// Контуры фигуры: внешние и внутренние (дырки).
    public let contours: [[Vec2]]

    /// Габариты фигуры в миллиметрах.
    public let bounds: Rect2

    public init(contours: [[Vec2]], bounds: Rect2) {
        self.contours = contours
        self.bounds = bounds
    }

    /// Площадь фигуры по правилу заливки even-odd, мм².
    ///
    /// Внешний контур даёт положительную площадь, вложенный в него контур
    /// (дырка) — отрицательную. Поэтому у кольца площадь равна
    /// π(R² − r²), а не сумме площадей окружностей.
    public var area: Double {
        var total = 0.0
        for (index, contour) in contours.enumerated() {
            let contourArea = abs(OrnamentShape.signedArea(contour))
            guard contourArea > 0 else { continue }

            // Глубина вложенности: сколько других контуров содержат эту фигуру.
            let point = OrnamentShape.interiorPoint(of: contour)
            var depth = 0
            for (otherIndex, other) in contours.enumerated() where otherIndex != index {
                if OrnamentShape.contains(other, point: point) { depth += 1 }
            }
            total += depth.isMultiple(of: 2) ? contourArea : -contourArea
        }
        return abs(total)
    }

    /// Ориентированная площадь контура (формула Гаусса), мм².
    public static func signedArea(_ contour: [Vec2]) -> Double {
        guard contour.count >= 3 else { return 0 }
        var sum = 0.0
        for index in contour.indices {
            let current = contour[index]
            let next = contour[(index + 1) % contour.count]
            sum += current.x * next.y - next.x * current.y
        }
        return sum / 2
    }

    /// Точка строго внутри контура.
    ///
    /// Берётся середина хорды между соседями самой левой вершины: левая
    /// вершина многоугольника всегда выпуклая, поэтому такая точка лежит
    /// внутри фигуры.
    static func interiorPoint(of contour: [Vec2]) -> Vec2 {
        guard !contour.isEmpty else { return Vec2(x: 0, y: 0) }
        guard contour.count >= 3 else { return contour[0] }

        var leftmost = 0
        for index in contour.indices where contour[index].x < contour[leftmost].x {
            leftmost = index
        }
        let count = contour.count
        let previous = contour[(leftmost + count - 1) % count]
        let next = contour[(leftmost + 1) % count]
        let candidate = Vec2(x: (previous.x + next.x) / 2, y: (previous.y + next.y) / 2)
        return contains(contour, point: candidate) ? candidate : contour[leftmost]
    }

    /// Находится ли точка внутри многоугольника (правило нечётности).
    static func contains(_ polygon: [Vec2], point: Vec2) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i]
            let b = polygon[j]
            if (a.y > point.y) != (b.y > point.y) {
                let t = (point.y - a.y) / (b.y - a.y)
                let x = a.x + t * (b.x - a.x)
                if point.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}

/// Масштабирует, поворачивает и зеркалит орнамент.
///
/// - Parameters:
///   - sizeMM: больший из двух габаритов результата в миллиметрах;
///   - rotationDegrees: поворот в градусах против часовой стрелки, Y вверх;
///   - mirrored: отражение относительно оси Y (знак X меняется);
///   - center: центр результата в миллиметрах.
public func transformed(
    _ shape: OrnamentShape,
    sizeMM: Double,
    rotationDegrees: Double,
    mirrored: Bool = false,
    center: Vec2 = Vec2(x: 0, y: 0)
) -> OrnamentShape {
    let longest = max(shape.bounds.width, shape.bounds.height)
    let scale = longest > 0 ? sizeMM / longest : 1
    let radians = rotationDegrees * .pi / 180
    let cosAngle = cos(radians)
    let sinAngle = sin(radians)
    let origin = shape.bounds.center

    var contours: [[Vec2]] = []
    for contour in shape.contours {
        var mapped: [Vec2] = []
        mapped.reserveCapacity(contour.count)
        for point in contour {
            var x = point.x - origin.x
            let y = point.y - origin.y
            if mirrored { x = -x }
            let rotatedX = x * cosAngle - y * sinAngle
            let rotatedY = x * sinAngle + y * cosAngle
            mapped.append(Vec2(x: rotatedX * scale, y: rotatedY * scale))
        }
        contours.append(mapped)
    }

    // Сдвигаем так, чтобы центр результата совпал с `center`.
    let rawBounds = ornamentBounds(of: contours)
    let rawCenter = rawBounds.center
    let shifted = contours.map { contour in
        contour.map { point in
            Vec2(
                x: point.x - rawCenter.x + center.x,
                y: point.y - rawCenter.y + center.y
            )
        }
    }

    return OrnamentShape(contours: shifted, bounds: ornamentBounds(of: shifted))
}

/// Габариты набора контуров в миллиметрах.
func ornamentBounds(of contours: [[Vec2]]) -> Rect2 {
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
    guard minimum.x <= maximum.x, minimum.y <= maximum.y else {
        return Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 0, y: 0))
    }
    return Rect2(min: minimum, max: maximum)
}
