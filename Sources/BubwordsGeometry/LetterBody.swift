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

/// Тело буквы — «надутый» штрих: в сечении поперёк штриха окружность,
/// срезанная плоскостью стола (усечённый круг).
///
/// Метод — «уровневое множество» (`Manifold.levelSet`) по полю штриха
/// (см. `StrokeField`): поле знакового расстояния до контура глифа даёт
/// поперечную координату сечения, а локальная полуширина штриха — радиус
/// окружности. Знак функции в Manifold положительный ВНУТРИ тела; низ тела
/// остаётся плоским на z = 0, `smoothOut` не применяется.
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

    let solid = try levelSetBody(
        outline: outline,
        shape: shape,
        edgeLengthMM: levelSetEdgeLengthMM
    )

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


// MARK: - Профиль буквы

/// Профиль буквы: поле штриха и параметры сечения.
///
/// Хранит всё, из чего складывается форма тела: поле штриха (знаковое
/// расстояние до контура и локальная полуширина), высоту буквы и расширение
/// штриха. По этим данным сечение штриха — окружность, срезанная плоскостью
/// стола (усечённый круг).
struct LetterProfile {

    /// Поле штриха буквы.
    let field: StrokeField
    /// Высота буквы над столом, мм.
    let thicknessMM: Double
    /// Расширение штриха, мм.
    let expansionMM: Double
    /// Нижняя граница локальной полуширины штриха, мм.
    let minHalfWidthMM: Double

    init(outline: GlyphOutline, shape: LetterShape) {
        thicknessMM = shape.thicknessMM
        expansionMM = shape.strokeExpansionMM
        field = StrokeField.build(
            contours: outline.contours,
            bounds: outline.bounds,
            margin: shape.strokeExpansionMM + shape.thicknessMM / 2 + fieldMarginMM,
            spacing: fieldSpacingMM
        )
        // Слишком тонкие края (шум поля расстояния) не должны раздувать штрих
        // в шар: полуширина ограничена снизу долей самой толстой части буквы.
        minHalfWidthMM = max(field.maxHalfWidth * minHalfWidthShare, 0.2)
    }

    /// Сечение штриха в точке плана: окружность и поперечная координата.
    ///
    /// Поперечная координата — расстояние от медиальной оси штриха. Внутри
    /// буквы оно равно разности полуширины и расстояния до контура, за её
    /// пределами — сумме (расстояние до контура берётся со знаком минус).
    func section(at point: Vec2) -> (profile: TubeProfile, lateral: Double) {
        let sample = field.sample(point.x, point.y)
        let halfWidth = max(sample.halfWidth, minHalfWidthMM)
        let profile = TubeProfile(heightMM: thicknessMM, halfWidthMM: halfWidth + expansionMM)
        return (profile, halfWidth - sample.distance)
    }

    /// Высота верхней поверхности буквы в точке плана, мм.
    func topHeight(at point: Vec2) -> Double {
        let section = section(at: point)
        return section.profile.height(lateral: section.lateral)
    }

    /// Наибольший выход тела за контур глифа, мм.
    ///
    /// Тело шире своего основания: окружность сечения выходит за край штриха
    /// на величину `radius − halfWidth`. Этот выступ — «надутость» буквы.
    var maxBulgeMM: Double {
        var bulge = 0.0
        for value in field.halfWidth {
            let halfWidth = max(value, minHalfWidthMM)
            let profile = TubeProfile(heightMM: thicknessMM, halfWidthMM: halfWidth + expansionMM)
            bulge = max(bulge, profile.radiusMM - halfWidth)
        }
        return bulge
    }
}

// MARK: - Тело уровневого множества

/// Тело буквы как изо-поверхность знаковой функции штриха.
///
/// Форма — «надутый» штрих. В сечении поперёк штриха получается окружность,
/// срезанная плоскостью стола (усечённый круг): плоское основание на столе и
/// круглая дуга сверху и по бокам. Прямых вертикальных стенок нет.
///
/// Окружность сечения проходит через край основания штриха и касается верха
/// буквы, поэтому её радиус и высота центра однозначно задаются высотой
/// буквы и полушириной штриха (см. `TubeProfile`).
private func levelSetBody(
    outline: GlyphOutline,
    shape: LetterShape,
    edgeLengthMM: Double = 0.5
) throws -> Manifold<Vec3> {
    let profile = LetterProfile(outline: outline, shape: shape)

    // Тело выходит за контур глифа: окружность сечения шире своего
    // основания. Этот выступ («надутость») задаёт запас габаритов сетки.
    let margin = profile.maxBulgeMM + gridMarginMM

    // Тело не должно касаться границ сетки: запас по XY и по 1 мм по Z.
    let bounds = (
        min: Vec3(
            x: outline.bounds.min.x - margin,
            y: outline.bounds.min.y - margin,
            z: -1.0
        ),
        max: Vec3(
            x: outline.bounds.max.x + margin,
            y: outline.bounds.max.y + margin,
            z: shape.thicknessMM + 1.0
        )
    )

    return Manifold<Vec3>.levelSet(bounds: bounds, edgeLength: edgeLengthMM) { point in
        // В Manifold знак положительный ВНУТРИ тела (иначе получается коробка
        // с выемкой вместо тела).
        let section = profile.section(at: Vec2(x: point.x, y: point.y))
        let radius = section.profile.radiusMM

        let inside = radius * radius
            - section.lateral * section.lateral
            - (point.z - section.profile.centerMM) * (point.z - section.profile.centerMM)

        // Стол режет окружность снизу: тело стоит на плоскости z = 0.
        return min(inside, point.z)
    }
}

/// Профиль сечения штриха: окружность, срезанная плоскостью стола.
///
/// Окружность проходит через край основания штриха (полуширина `halfWidthMM`)
/// и касается верха буквы (высота `heightMM`). Отсюда её радиус и высота
/// центра: окружность срезана плоскостью стола — это и есть усечённый круг.
struct TubeProfile {
    /// Радиус окружности сечения, мм.
    let radiusMM: Double
    /// Высота центра окружности над столом, мм.
    let centerMM: Double

    init(heightMM: Double, halfWidthMM: Double) {
        let height = max(heightMM, 0.001)
        let half = max(halfWidthMM, 0.001)
        radiusMM = (height * height + half * half) / (2 * height)
        centerMM = height - radiusMM
    }

    /// Высота верхней поверхности штриха на расстоянии `lateral` от
    /// медиальной оси, мм.
    func height(lateral: Double) -> Double {
        let squared = radiusMM * radiusMM - lateral * lateral
        guard squared > 0 else { return 0 }
        return centerMM + squared.squareRoot()
    }
}

/// Шаг сетки поля штриха, мм.
///
/// Поле должно быть мельче шага уровневого множества: иначе огранка тела
/// повторит сетку поля.
private let fieldSpacingMM = 0.35

/// Запас сетки поля за габариты глифа, мм.
private let fieldMarginMM = 2.0

/// Запас габаритов сетки уровневого множества за контур глифа, мм.
private let gridMarginMM = 1.5

/// Доля самой толстой части буквы, ниже которой полуширину штриха не
/// опускаем: края штриха не должны превращаться в шар.
private let minHalfWidthShare = 0.15

/// Выступ тела буквы за её контур, мм.
///
/// Тело шире контура шрифта: окружность сечения выходит за край штриха. Этот
/// выступ («надутость») нужно учитывать при вписывании слова в стол: тела
/// букв выходят за контуры глифов.
///
/// Оценка берётся по самой толстой части буквы: у неё выступ минимальный, а у
/// более тоньких штрихов он больше — на сколько, зависит от шрифта.
func bodyBulgeMM(outline: GlyphOutline, shape: LetterShape) -> Double {
    let probe = ContourDistance(contours: outline.contours)
    let halfWidth = maxInradius(probe, bounds: outline.bounds)
    let profile = TubeProfile(
        heightMM: shape.thicknessMM,
        halfWidthMM: halfWidth + shape.strokeExpansionMM
    )
    return max(0, profile.radiusMM - halfWidth)
}

/// Наибольшее расстояние от внутренности буквы до её контура, мм.
///
/// Это половина ширины самой толстой части буквы: расстояние считается точно
/// (по всем отрезкам контура), поэтому результат не зависит от сетки поиска.
func maxInradius(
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
