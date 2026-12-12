import Foundation
import BubwordsCore
import Manifold3D

/// Параметры тела буквы (в миллиметрах).
///
/// Определение живёт в `BubwordsCore` (файл `Model/LetterShape.swift`):
/// на этот тип ссылается модель проекта, а `BubwordsCore` не может зависеть
/// от `BubwordsGeometry`. Здесь объявлен `typealias`, поэтому публичное имя
/// `BubwordsGeometry.LetterShape` продолжает работать.
public typealias LetterShape = BubwordsCore.LetterShape

/// Ошибки построения геометрии буквы.
public enum GeometryError: Error, Equatable {
    /// Контур глифа пуст — строить тело не из чего.
    case emptyOutline
    /// Manifold построил несвязное или вывернутое тело.
    case notManifold
    /// Параметры тела недопустимы.
    case invalidParameters(String)
}

/// Сечение буквы по контуру глифа.
///
/// Правило заливки по умолчанию — `nonZero`: именно оно соответствует знаковой
/// функции расстояния, по которой строится тело (см. `makeLetterBody`).
public func letterSection(
    _ outline: GlyphOutline,
    fillRule: CrossSection<Vec2>.FillRule = .nonZero
) throws -> CrossSection<Vec2> {
    let polygons = outline.contours
        .filter { $0.count >= 3 }
        .map { Polygon(vertices: $0) }

    guard !polygons.isEmpty else {
        throw GeometryError.emptyOutline
    }

    return CrossSection<Vec2>(polygons: polygons, fillRule: fillRule)
}

/// Тело буквы со скруглением верхней кромки.
///
/// Метод — «уровневое множество» (`Manifold.levelSet`) с точной функцией
/// расстояния до контура буквы (см. `docs/spike-rounding.md`, раздел 4).
/// Знак функции в Manifold положительный ВНУТРИ тела; низ тела остаётся
/// плоским на z = 0, `smoothOut` не применяется.
///
/// - Parameters:
///   - outline: контур буквы;
///   - shape: параметры тела;
///   - levelSetEdgeLengthMM: шаг сетки уровневого множества, мм. Крупнее шаг —
///     легче и быстрее тело (уровень качества `preview`);
///   - refineToleranceMM: допуск уточнения геометрии, мм.
public func makeLetterBody(
    _ outline: GlyphOutline,
    shape: LetterShape,
    levelSetEdgeLengthMM: Double = 0.5,
    refineToleranceMM: Double = 0.05
) throws -> TriangleMesh {
    try validate(shape)

    let section = try letterSection(outline, fillRule: .nonZero)
    guard !section.isEmpty else {
        throw GeometryError.emptyOutline
    }

    let solid: Manifold<Vec3>
    if shape.roundnessMM == 0 {
        // Без скругления — точная призма: объём равен площади сечения × толщине.
        solid = section.extrude(height: shape.thicknessMM)
    } else {
        solid = try levelSetBody(
            outline: outline,
            shape: shape,
            edgeLengthMM: levelSetEdgeLengthMM
        )
    }

    guard solid.status == nil else {
        throw GeometryError.notManifold
    }

    // Доводка меша: без `smoothOut` — он выгибает тело наружу и опускает низ
    // ниже z = 0.
    //
    // Уточнение по допуску убирает «гребёнку» на стенках: без него изоповерхность
    // видно ступеньками сетки. Допуск черновика крупнее, поэтому уточнение
    // заметно дешевле, чем при экспорте.
    let refined = solid.refine(edgeLength: 1.0).refine(tolerance: refineToleranceMM)

    guard refined.status == nil else {
        throw GeometryError.notManifold
    }

    let mesh = refined.meshGL()
    let indices = mesh.triangles.flatMap { [UInt32($0.a), UInt32($0.b), UInt32($0.c)] }
    return TriangleMesh(vertices: snapBottom(mesh.vertices), indices: indices)
}

/// Прижимает нижнюю полосу тела к плоскости стола.
///
/// Извлечение изоповерхности по сетке со стороной 0,5 мм скругляет острый угол
/// между стенкой и низом: часть вершин низа оказывается на высоте до 0,01 мм.
/// Эти вершины опускаются на z = 0 — низ становится строго плоским, а буква
/// печатается без поддержек.
private func snapBottom(_ vertices: [Vec3]) -> [Vec3] {
    vertices.map { vertex in
        guard vertex.z < bottomSnapMM else { return vertex }
        return Vec3(x: vertex.x, y: vertex.y, z: 0)
    }
}

/// Высота полосы, прижимаемой к плоскости стола, мм.
private let bottomSnapMM = 0.01


// MARK: - Тело уровневого множества

/// Тело буквы как изо-поверхность знаковой функции расстояния.
private func levelSetBody(
    outline: GlyphOutline,
    shape: LetterShape,
    edgeLengthMM: Double = 0.5
) throws -> Manifold<Vec3> {
    let distance = ContourDistance(contours: outline.contours)
    let thickness = shape.thicknessMM
    let radius = shape.roundnessMM
    let expansion = shape.strokeExpansionMM

    // Тело не должно касаться границ сетки: запас 1,5 мм по XY и по 1 мм по Z.
    // Расширение штриха добавляется к габаритам контура.
    let bounds = (
        min: Vec3(
            x: outline.bounds.min.x - expansion - 1.5,
            y: outline.bounds.min.y - expansion - 1.5,
            z: -1.0
        ),
        max: Vec3(
            x: outline.bounds.max.x + expansion + 1.5,
            y: outline.bounds.max.y + expansion + 1.5,
            z: thickness + 1.0
        )
    )

    return Manifold<Vec3>.levelSet(bounds: bounds, edgeLength: edgeLengthMM) { point in
        // В Manifold знак положительный ВНУТРИ тела (иначе получается коробка
        // с выемкой вместо тела).
        //
        // Расширение штриха сдвигает границу тела наружу: к расстоянию до
        // контура добавляется `expansion`, поэтому тело становится массивнее,
        // а профиль верха отсчитывается уже от новой границы.
        let d = distance.distance(point.x, point.y) + expansion
        let cap = topHeight(d: max(d, 0), radius: radius, thickness: thickness)
        return min(d, min(point.z, cap - point.z))
    }
}

/// Высота верхней поверхности буквы в точке, отстоящей от контура на `d` (внутрь).
///
/// Профиль — четверть окружности радиуса `R`: от стенки (d = 0, z = H − R)
/// до верхней площадки (d = R, z = H).
@inline(__always)
func topHeight(d: Double, radius R: Double, thickness H: Double) -> Double {
    if d >= R { return H }
    let t = R - max(d, 0)
    let squared = max(0, R * R - t * t)
    return H - R + squared.squareRoot()
}

// MARK: - Проверка параметров

private func validate(_ shape: LetterShape) throws {
    guard shape.capHeightMM > 0 else {
        throw GeometryError.invalidParameters("Высота заглавных должна быть положительной")
    }
    guard shape.thicknessMM > 0 else {
        throw GeometryError.invalidParameters("Толщина должна быть положительной")
    }
    guard shape.roundnessMM >= 0 else {
        throw GeometryError.invalidParameters("Радиус скругления не может быть отрицательным")
    }
    guard shape.strokeExpansionMM >= 0 else {
        throw GeometryError.invalidParameters("Расширение штриха не может быть отрицательным")
    }
    guard shape.bottomChamferMM == 0 else {
        throw GeometryError.invalidParameters("Нижний фасок в этой версии не поддерживается")
    }
}

// MARK: - Знаковое расстояние до контура

/// Точное расстояние до контура буквы (внутрь — положительное).
///
/// Ускорение: равномерная сетка для поиска ближайшего отрезка и построчная
/// структура для подсчёта числа навиганий (правило заливки `nonZero`).
final class ContourDistance: @unchecked Sendable {
    private struct Segment {
        let ax: Double
        let ay: Double
        let bx: Double
        let by: Double
    }

    private let segments: [Segment]
    private let cell: Double
    private let minX: Double
    private let minY: Double
    private let cols: Int
    private let rows: Int
    private let buckets: [[Int]]
    private let rowHeight: Double
    private let rowMinY: Double
    private let rowBuckets: [[Int]]

    init(contours: [[Vec2]], cell: Double = 10.0, rowHeight: Double = 0.25) {
        var segs: [Segment] = []
        for contour in contours where contour.count >= 3 {
            for index in 0..<contour.count {
                let a = contour[index]
                let b = contour[(index + 1) % contour.count]
                segs.append(Segment(ax: a.x, ay: a.y, bx: b.x, by: b.y))
            }
        }
        self.segments = segs
        self.cell = cell

        var minX = Double.infinity
        var minY = Double.infinity
        var maxX = -Double.infinity
        var maxY = -Double.infinity
        for s in segs {
            minX = min(minX, s.ax, s.bx)
            maxX = max(maxX, s.ax, s.bx)
            minY = min(minY, s.ay, s.by)
            maxY = max(maxY, s.ay, s.by)
        }
        if segs.isEmpty {
            minX = 0
            minY = 0
            maxX = 0
            maxY = 0
        }
        self.minX = minX
        self.minY = minY
        let cols = max(1, Int((maxX - minX) / cell) + 1)
        let rows = max(1, Int((maxY - minY) / cell) + 1)
        self.cols = cols
        self.rows = rows

        var buckets = Array(repeating: [Int](), count: cols * rows)
        for (index, s) in segs.enumerated() {
            let c0 = Int((min(s.ax, s.bx) - minX) / cell)
            let c1 = Int((max(s.ax, s.bx) - minX) / cell)
            let r0 = Int((min(s.ay, s.by) - minY) / cell)
            let r1 = Int((max(s.ay, s.by) - minY) / cell)
            for c in c0...c1 {
                for r in r0...r1 {
                    buckets[r * cols + c].append(index)
                }
            }
        }
        self.buckets = buckets

        self.rowHeight = rowHeight
        self.rowMinY = minY - rowHeight
        let rowCount = max(1, Int((maxY - minY) / rowHeight) + 2)
        var rowBuckets = Array(repeating: [Int](), count: rowCount)
        for (index, s) in segs.enumerated() {
            let lo = min(s.ay, s.by)
            let hi = max(s.ay, s.by)
            let r0 = max(0, Int((lo - rowMinY) / rowHeight))
            let r1 = min(rowCount - 1, Int((hi - rowMinY) / rowHeight))
            for r in r0...r1 {
                rowBuckets[r].append(index)
            }
        }
        self.rowBuckets = rowBuckets
    }

    var segmentCount: Int { segments.count }

    /// Знаковое расстояние: положительное внутри буквы, отрицательное снаружи.
    func distance(_ x: Double, _ y: Double) -> Double {
        let c = min(max(Int((x - minX) / cell), 0), cols - 1)
        let r = min(max(Int((y - minY) / cell), 0), rows - 1)
        var best = Double.infinity
        for dr in -1...1 {
            for dc in -1...1 {
                let rr = r + dr
                let cc = c + dc
                guard rr >= 0, rr < rows, cc >= 0, cc < cols else { continue }
                for index in buckets[rr * cols + cc] {
                    let s = segments[index]
                    let vx = s.bx - s.ax
                    let vy = s.by - s.ay
                    let wx = x - s.ax
                    let wy = y - s.ay
                    let len2 = vx * vx + vy * vy
                    var t = len2 > 0 ? (wx * vx + wy * vy) / len2 : 0
                    t = min(max(t, 0), 1)
                    let dx = wx - t * vx
                    let dy = wy - t * vy
                    let d2 = dx * dx + dy * dy
                    if d2 < best { best = d2 }
                }
            }
        }
        var d = best.isFinite ? best.squareRoot() : cell
        if d > cell { d = cell }
        return windingNumber(x, y) != 0 ? d : -d
    }

    /// Число навиганий вокруг точки (правило заливки `nonZero`).
    ///
    /// Луч в направлении +x; пересечения с контурами считаются со знаком
    /// (вверх — +1, вниз — −1). Ненулевое число навиганий означает «внутри».
    private func windingNumber(_ x: Double, _ y: Double) -> Int {
        let row = min(max(Int((y - rowMinY) / rowHeight), 0), rowBuckets.count - 1)
        var winding = 0
        for index in rowBuckets[row] {
            let s = segments[index]
            let y1 = s.ay
            let y2 = s.by
            if y1 <= y, y < y2 {
                let t = (y - y1) / (y2 - y1)
                let xc = s.ax + t * (s.bx - s.ax)
                if xc > x { winding += 1 }
            } else if y2 <= y, y < y1 {
                let t = (y - y1) / (y2 - y1)
                let xc = s.ax + t * (s.bx - s.ax)
                if xc > x { winding -= 1 }
            }
        }
        return winding
    }
}
