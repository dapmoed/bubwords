import Foundation
import BubwordsCore
import Manifold3D

/// Размещение орнамента на букве.
///
/// Определение живёт в `BubwordsCore` (файл `Model/ReliefSpec.swift`):
/// на этот тип ссылается модель проекта. Здесь объявлен `typealias`, поэтому
/// публичное имя `BubwordsGeometry.OrnamentPlacement` продолжает работать.
public typealias OrnamentPlacement = BubwordsCore.OrnamentPlacement

/// Параметры рельефа на букве.
///
/// Определение живёт в `BubwordsCore` (см. `OrnamentPlacement`); здесь объявлен
/// `typealias`, поэтому публичное имя `BubwordsGeometry.ReliefSpec` продолжает
/// работать.
public typealias ReliefSpec = BubwordsCore.ReliefSpec

/// След орнамента на букве: контур, обрезанный по внутренней области буквы.
///
/// Орнамент переносится в `placement` (масштаб, поворот, зеркалирование),
/// после чего обрезается областью `letter.offset(amount: -edgeMarginMM)` —
/// то есть отступом от края буквы на `edgeMarginMM` миллиметров.
///
/// - Throws: `GeometryError.emptyOutline`, если орнамент не пересекается с
///   буквой — след пуст, наносить рельеф не по чему.
public func ornamentFootprint(
    outline: GlyphOutline,
    ornament: OrnamentShape,
    placement: OrnamentPlacement,
    relief: ReliefSpec,
    expansionMM: Double = 0
) throws -> CrossSection<Vec2> {
    guard relief.edgeMarginMM >= 0 else {
        throw GeometryError.invalidParameters("Отступ орнамента от края буквы не может быть отрицательным")
    }
    guard expansionMM >= 0 else {
        throw GeometryError.invalidParameters("Расширение штриха не может быть отрицательным")
    }

    let letter = try letterSection(outline)
    guard !letter.isEmpty else {
        throw GeometryError.emptyOutline
    }

    // Силуэт буквы: контур глифа, раздутый на расширение штриха. Рельеф
    // наносится только там, где орнамент закрывает реальное тело, поэтому
    // след обрезается именно по силуэту, а не по исходному контуру.
    let silhouette = expansionMM > 0
        ? letter.offset(amount: expansionMM)
        : letter

    // Центр орнамента задан относительно центра габаритов буквы.
    let letterCenter = outline.bounds.center
    let ornamentSection = try placedOrnamentSection(
        ornament: ornament,
        placement: placement,
        center: Vec2(
            x: letterCenter.x + placement.center.x,
            y: letterCenter.y + placement.center.y
        )
    )

    // Отрицательный отступ сжимает букву внутрь (см. Manifold: положительный
    // delta расширяет внешние контуры и стягивает внутренние).
    let inner = relief.edgeMarginMM > 0
        ? silhouette.offset(amount: -relief.edgeMarginMM)
        : silhouette

    let footprint = ornamentSection.boolean(.intersection, with: inner)

    // Пустой след — орнамент не попал на букву (или попал только на край,
    // срезанный отступом). Дальше по пустому сечению строится вырожденное
    // тело, и Manifold сообщил бы о нём «не Manifold». Поэтому пустой след
    // отсекается здесь, с понятной ошибкой.
    guard !footprint.isEmpty else {
        throw GeometryError.emptyOutline
    }

    return footprint
}

/// Сечение орнамента, перенесённого на букву по её параметрам положения.
///
/// Орнамент переносится (масштаб, поворот, зеркало) в систему координат
/// буквы; внутренние контуры (дырки) вычитаются правилом нечётности.
func placedOrnamentSection(
    ornament: OrnamentShape,
    placement: OrnamentPlacement,
    center: Vec2
) throws -> CrossSection<Vec2> {
    let placed = transformed(
        ornament,
        sizeMM: placement.sizeMM,
        rotationDegrees: placement.rotationDegrees,
        mirrored: placement.mirrored,
        center: center
    )

    let polygons = placed.contours
        .filter { $0.count >= 3 }
        .map { Polygon(vertices: $0) }
    guard !polygons.isEmpty else {
        throw GeometryError.emptyOutline
    }

    return CrossSection<Vec2>(polygons: polygons, fillRule: .evenOdd)
}

/// Покрытие буквы орнаментом.
///
/// Это доля площади буквы, закрытая орнаментом: она показывает, какую
/// часть буквы займёт рельеф. Орнамент может выходить за край буквы — тогда
/// закрытая часть меньше ста процентов.
public enum OrnamentCoverage {

    /// Доля буквы, закрытая орнаментом (0…1).
    public static func ratio(
        outline: GlyphOutline,
        ornament: OrnamentShape,
        placement: OrnamentPlacement
    ) -> Double {
        guard let letter = try? letterSection(outline), !letter.isEmpty else { return 0 }
        let letterArea = abs(letter.area)
        guard letterArea > 0 else { return 0 }

        let letterCenter = outline.bounds.center
        guard let section = try? placedOrnamentSection(
            ornament: ornament,
            placement: placement,
            center: Vec2(
                x: letterCenter.x + placement.center.x,
                y: letterCenter.y + placement.center.y
            )
        ) else { return 0 }

        let overlap = section.boolean(.intersection, with: letter)
        let ratio = abs(overlap.area) / letterArea
        return min(1, max(0, ratio))
    }
}

/// Наносит рельеф на тело буквы.
///
/// Выпуклый рельеф: над поверхностью буквы поднимается слой толщиной
/// `depthMM` в пределах следа орнамента. Вдавленный: такой же слой
/// вырезается из тела.
///
/// Боковые стенки рельефа наклонены: след орнамента на каждой высоте
/// сужается от `softnessMM` у основания к нулю у вершины, поэтому у рельефа
/// нет вертикальных стенок — края получаются мягкими. Сужение задаётся
/// ступенями (по умолчанию четыре), каждая ступень — отдельная булева
/// операция, поэтому число ступеней напрямую влияет на время построения.
///
/// - Throws: `GeometryError.emptyOutline`, если след орнамента пуст.
public func applyRelief(
    body: TriangleMesh,
    footprint: CrossSection<Vec2>,
    thicknessMM: Double,
    relief: ReliefSpec
) throws -> TriangleMesh {
    guard relief.depthMM >= 0 else {
        throw GeometryError.invalidParameters("Глубина рельефа не может быть отрицательной")
    }
    guard relief.softnessMM >= 0 else {
        throw GeometryError.invalidParameters("Смягчение рельефа не может быть отрицательным")
    }

    // Пустой след орнамента: строить нечего. Без этой проверки вырожденное
    // тело давало бы «не Manifold» вместо понятной ошибки.
    guard !footprint.isEmpty else {
        throw GeometryError.emptyOutline
    }

    let solid = try manifold(from: body)
    let result = try applyRelief(
        body: solid,
        footprint: footprint,
        thicknessMM: thicknessMM,
        relief: relief
    )

    guard result.status == nil else {
        throw GeometryError.notManifold
    }

    let mesh = result.meshGL()
    let indices = mesh.triangles.flatMap { [UInt32($0.a), UInt32($0.b), UInt32($0.c)] }
    return TriangleMesh(vertices: snapBottom(mesh.vertices), indices: indices)
}

/// Наносит рельеф на тело Manifold (внутренняя часть API).
private func applyRelief(
    body: Manifold<Vec3>,
    footprint: CrossSection<Vec2>,
    thicknessMM: Double,
    relief: ReliefSpec
) throws -> Manifold<Vec3> {
    guard relief.depthMM >= 0 else {
        throw GeometryError.invalidParameters("Глубина рельефа не может быть отрицательной")
    }
    guard relief.softnessMM >= 0 else {
        throw GeometryError.invalidParameters("Смягчение рельефа не может быть отрицательным")
    }

    // Нулевая глубина — тело не меняется.
    guard relief.depthMM > 0 else {
        return body
    }

    let depth = relief.depthMM
    let stepCount = max(1, reliefSteps)
    let step = depth / Double(stepCount)

    // Колонка намеренно выше тела: совпадающих плоскостей не возникает.
    let columnHeight = thicknessMM + depth + 10

    func prism(_ section: CrossSection<Vec2>) -> Manifold<Vec3> {
        section.extrude(height: columnHeight).translate(Vec3(x: 0, y: 0, z: -1))
    }

    func eroded(_ amount: Double) -> CrossSection<Vec2> {
        guard amount > 0.01 else { return footprint }
        return footprint.offset(amount: -amount)
    }

    switch relief.mode {
    case .emboss:
        // Ступени поднимаются над поверхностью буквы: каждая ступень —
        // полоса между двумя сдвинутыми копиями тела.
        //
        // Полосы перекрываются и заходят под поверхность тела: иначе
        // границы ступеней совпадают точно, булева операция оставляет
        // «двойную стенку» из двух совпадающих граней, и экспортированное
        // тело перестаёт быть замкнутым (Bambu Studio: `manifold = no`).
        var reliefSolid: Manifold<Vec3>?
        for index in 1...stepCount {
            let upperShift = step * Double(index)
            let lowerShift = step * Double(index - 1) - reliefOverlapMM
            let band = body
                .translate(Vec3(x: 0, y: 0, z: upperShift))
                .boolean(.difference, with: body.translate(Vec3(x: 0, y: 0, z: lowerShift)))
            // Сужение следа: у вершины рельефа след полный, у основания
            // сужен на softnessMM.
            let inset = relief.softnessMM * (1 - upperShift / depth)
            let piece = band.boolean(.intersection, with: prism(eroded(inset)))
            reliefSolid = reliefSolid.map { $0.boolean(.union, with: piece) } ?? piece
        }
        guard let reliefSolid else { return body }
        return body.boolean(.union, with: reliefSolid)

    case .deboss:
        // Ступени вырезаются вглубь тела: полоса между двумя сдвинутыми
        // вниз копиями тела.
        //
        // Полосы перекрываются, а верхняя ступень выходит над поверхность
        // тела — по той же причине, что и в выпуклом рельефе: точно
        // совпадающие грани дают «двойную стенку» и незамкнутое тело.
        var cut: Manifold<Vec3>?
        for index in 1...stepCount {
            let upperShift = step * Double(index) + reliefOverlapMM
            let lowerShift = step * Double(index - 1)
            let band = body
                .translate(Vec3(x: 0, y: 0, z: -depth + upperShift))
                .boolean(.difference, with: body.translate(Vec3(x: 0, y: 0, z: -depth + lowerShift)))
            // Сужение следа: у поверхности след полный, в глубине сужен
            // на softnessMM.
            let inset = relief.softnessMM * upperShift / depth
            let piece = band.boolean(.intersection, with: prism(eroded(inset)))
            cut = cut.map { $0.boolean(.union, with: piece) } ?? piece
        }
        guard let cut else { return body }
        return body.boolean(.difference, with: cut)
    }
}

/// Перекрытие соседних ступеней рельефа, мм.
///
/// Ступени рельефа строятся как полосы между сдвинутыми копиями тела.
/// Если границы соседних полос совпадают точно, булева операция объединяет
/// две грани, лежащие одна на другой: в меше остаётся «двойная стенка» с
/// нулевой толщиной, и после сварки вершин ребро оказывается общим для
/// четырёх граней — тело перестаёт быть замкнутым (Bambu Studio:
/// `manifold = no`). Перекрытие в полсанни-миллиметра убирает совпадение.
private let reliefOverlapMM = 0.05

/// Число ступеней, приближающих наклон боковых стенок рельефа.
///
/// Чем больше ступеней, тем мельче вертикальные уступы на боковой стенке
/// (высота уступа — `depthMM / reliefSteps`), но и тем больше булевых
/// операций при построении.
private let reliefSteps = 8

/// Прижимает нижнюю полосу к плоскости стола (см. `LetterBody.snapBottom`).
private func snapBottom(_ vertices: [Vec3]) -> [Vec3] {
    vertices.map { vertex in
        guard vertex.z < bottomSnapMM else { return vertex }
        return Vec3(x: vertex.x, y: vertex.y, z: 0)
    }
}

/// Высота полосы, прижимаемой к плоскости стола, мм.
private let bottomSnapMM = 0.01

// MARK: - Преобразование сетки в Manifold

/// Собирает Manifold из треугольной сетки.
///
/// Помечается `private` намеренно: внутренняя (не `private`) функция, в
/// сигнатуре которой стоит generic-тип `Manifold<Vec3>` из C++-интеропа,
/// заставляет компилятор Swift 6.4.2 подгружать SIL модуля Manifold3D и
/// падает с «DESERIALIZATION FAILURE» при разборе `CrossSection.isEmpty`.
private func manifold(from mesh: TriangleMesh) throws -> Manifold<Vec3> {
    var triangles: [Triangle] = []
    triangles.reserveCapacity(mesh.indices.count / 3)
    for base in stride(from: 0, to: mesh.indices.count, by: 3) {
        triangles.append(
            Triangle(
                Int(mesh.indices[base]),
                Int(mesh.indices[base + 1]),
                Int(mesh.indices[base + 2])
            )
        )
    }

    let meshGL = MeshGL(vertices: mesh.vertices, triangles: triangles)
    do {
        return try Manifold(meshGL)
    } catch {
        throw GeometryError.notManifold
    }
}
