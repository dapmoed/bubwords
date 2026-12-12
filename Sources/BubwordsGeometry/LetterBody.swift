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
///
/// Форма — «надутая» подушка: у края буквы тело тонкое, к середине самой
/// толстой части оно поднимается до полной высоты. Плоской верхней площадки
/// нет: поверхность идёт дугой от края к вершине.
private func levelSetBody(
    outline: GlyphOutline,
    shape: LetterShape,
    edgeLengthMM: Double = 0.5
) throws -> Manifold<Vec3> {
    let thickness = shape.thicknessMM
    let expansion = shape.strokeExpansionMM

    // Радиус купола — половина ширины самой толстой части буквы. Он же
    // определяет, где заканчивается подъём и начинается вершина.
    let profile = domeProfile(outline: outline, shape: shape)
    let radius = profile.radiusMM

    // Быстрое расстояние должно быть точным до радиуса купола: иначе профиль
    // обрезается и на самой толстой части буквы появляется плоская площадка.
    let cell = max(16.0, radius + 6.0)
    let distance = ContourDistance(
        contours: outline.contours,
        cell: cell,
        maxDistance: min(radius + 1.0, cell)
    )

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
        let cap = profile.height(distance: d)
        return min(d, min(point.z, cap - point.z))
    }
}

/// Профиль верха буквы: купол вместо плоской площадки.
///
/// Высота поверхности в точке зависит от расстояния до края буквы: у самого
/// края она равна высоте стенки, а в середине самой толстой части буквы —
/// полной высоте. Переход плавный, без прямых участков.
///
/// - Parameters:
///   - radiusMM: половина ширины самой толстой части буквы, мм;
///   - heightMM: полная высота буквы, мм;
///   - fullness: полнота купола: 1 — острая «палатка», 2 — круглая дуга,
///     больше — ещё полнее.
struct DomeProfile {
    /// Радиус купола, мм.
    let radiusMM: Double
    /// Полная высота буквы, мм.
    let heightMM: Double
    /// Полнота купола.
    let fullness: Double

    /// Доля высоты, занятая вертикальной стенкой у края буквы.
    ///
    /// Стенка нужна, чтобы край буквы не сходился в ноль толщины: такой край
    /// печатается плохо.
    static let wallFraction = 0.1

    /// Высота верхней поверхности в точке на расстоянии `d` от края.
    func height(distance d: Double) -> Double {
        let wall = heightMM * DomeProfile.wallFraction
        let t = min(max(d, 0) / max(radiusMM, 0.001), 1)
        let dome = 1 - pow(1 - t, fullness)
        return wall + (heightMM - wall) * dome
    }

    /// Полнота купола по параметру «скругление» модели.
    ///
    /// Раньше этот параметр задавал радиус скругления верхней кромки; теперь
    /// он задаёт полноту купола: 0 — острая «палатка», 8 — круглая дуга,
    /// больше — ещё полнее и круглее.
    static func fullness(from roundnessMM: Double) -> Double {
        1 + max(roundnessMM, 0) / 8
    }
}

/// Профиль верха буквы для её контура и параметров.
///
/// Радиус купола — половина ширины самой толстой части буквы (с учётом
/// расширения штриха).
func domeProfile(outline: GlyphOutline, shape: LetterShape) -> DomeProfile {
    let probe = ContourDistance(contours: outline.contours)
    let inradius = maxInradius(probe, bounds: outline.bounds)
    return DomeProfile(
        radiusMM: max(inradius + shape.strokeExpansionMM, 0.5),
        heightMM: shape.thicknessMM,
        fullness: DomeProfile.fullness(from: shape.roundnessMM)
    )
}

/// Наибольшее расстояние от внутренности буквы до её контура, мм.
///
/// Это половина ширины самой толстой части буквы: она определяет радиус
/// купола. Расстояние считается точно (по всем отрезкам контура), поэтому
/// результат не зависит от сетки поиска.
private func maxInradius(
    _ distance: ContourDistance,
    bounds: Rect2,
    stepMM: Double = 0.4
) -> Double {
    var best = 0.0
    var y = bounds.min.y
    while y <= bounds.max.y {
        var x = bounds.min.x
        while x <= bounds.max.x {
            let value = distance.exactDistance(x, y)
            if value > best { best = value }
            x += stepMM
        }
        y += stepMM
    }
    return best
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

    /// Наибольшее расстояние, которое возвращает `distance(_:_:)`.
    ///
    /// Дальше этого расстояние не различается: для знаковой функции этого
    /// достаточно (знак определяется числом навигаций), а для профиля купола
    /// расстояние обрезается по радиусу купола.
    private let maxDistance: Double

    init(
        contours: [[Vec2]],
        cell: Double = 10.0,
        rowHeight: Double = 0.25,
        maxDistance: Double = 10.0
    ) {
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
        self.maxDistance = max(maxDistance, cell)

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
        if d > maxDistance { d = maxDistance }
        return windingNumber(x, y) != 0 ? d : -d
    }

    /// Точное расстояние до контура со знаком, без усечения и без сетки поиска.
    ///
    /// Перебираются все отрезки контура, поэтому результат не зависит от
    /// размера ячеек. Используется там, где нужна точная величина: например,
    /// половина ширины самой толстой части буквы.
    func exactDistance(_ x: Double, _ y: Double) -> Double {
        var best = Double.infinity
        for segment in segments {
            let vx = segment.bx - segment.ax
            let vy = segment.by - segment.ay
            let wx = x - segment.ax
            let wy = y - segment.ay
            let len2 = vx * vx + vy * vy
            var t = len2 > 0 ? (wx * vx + wy * vy) / len2 : 0
            t = min(max(t, 0), 1)
            let dx = wx - t * vx
            let dy = wy - t * vy
            let d2 = dx * dx + dy * dy
            if d2 < best { best = d2 }
        }
        let d = best.isFinite ? best.squareRoot() : cell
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
