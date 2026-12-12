import Foundation
import CoreText
import BubwordsCore
import Manifold3D

/// Результат сборки слова.
public struct WordBuild: Sendable {
    /// Итоговое тело слова (объединение букв).
    public let mesh: TriangleMesh
    /// Отдельные тела букв (с рельефом, если он задан).
    public let letterMeshes: [TriangleMesh]
    /// Раскладка слова на столе.
    public let layout: WordLayout
    /// Статистика итогового тела.
    public let stats: SolidStats

    public init(
        mesh: TriangleMesh,
        letterMeshes: [TriangleMesh],
        layout: WordLayout,
        stats: SolidStats
    ) {
        self.mesh = mesh
        self.letterMeshes = letterMeshes
        self.layout = layout
        self.stats = stats
    }
}

/// Положение орнамента по умолчанию: центр — в самой глубокой точке буквы.
///
/// У круглых и открытых букв («С», «О») середина габаритов пуста, поэтому
/// орнамент по умолчанию ставится туда, где буква реально есть — на штрих.
///
/// - Parameters:
///   - outline: контур буквы;
///   - sizeMM: больший габарит орнамента; если не задан, берётся половина
///     ширины штриха (но не больше 24 мм).
public func defaultOrnamentPlacement(
    outline: GlyphOutline,
    sizeMM: Double? = nil
) -> OrnamentPlacement {
    let analysis = interiorAnalysis(of: outline)
    let size = sizeMM ?? min(24, max(analysis.depth * 2, 6))

    return OrnamentPlacement(
        center: Vec2(
            x: analysis.center.x - outline.bounds.center.x,
            y: analysis.center.y - outline.bounds.center.y
        ),
        sizeMM: size
    )
}

/// Самая глубокая точка буквы и ширина штриха в ней.
private struct InteriorAnalysis {
    /// Точка внутри буквы в координатах контура.
    let center: Vec2
    /// Расстояние от точки до края буквы, мм.
    let depth: Double
}

/// Находит самую глубокую точку буквы (расстояние до края максимально).
///
/// Считается на сетке 1 мм: сначала отмечаются клетки внутри буквы, затем
/// выполняется расстояние Чебышёва (чамфер 3-4) до ближайшей внешней клетки.
private func interiorAnalysis(of outline: GlyphOutline) -> InteriorAnalysis {
    let bounds = outline.bounds
    let step = 1.0
    let columns = max(1, Int((bounds.width / step).rounded(.up)) + 1)
    let rows = max(1, Int((bounds.height / step).rounded(.up)) + 1)

    var inside = [Bool](repeating: false, count: columns * rows)
    for row in 0..<rows {
        for column in 0..<columns {
            let point = Vec2(
                x: bounds.min.x + Double(column) * step,
                y: bounds.min.y + Double(row) * step
            )
            inside[row * columns + column] = isInsideLetter(point, contours: outline.contours)
        }
    }

    var distance = [Double](repeating: .infinity, count: columns * rows)
    for index in inside.indices where !inside[index] {
        distance[index] = 0
    }

    // Прямой проход: расстояния от верхних и левых соседей.
    for row in 0..<rows {
        for column in 0..<columns {
            let index = row * columns + column
            var best = distance[index]
            if column > 0 { best = min(best, distance[index - 1] + 4) }
            if row > 0 {
                best = min(best, distance[index - columns] + 3)
                if column > 0 { best = min(best, distance[index - columns - 1] + 3) }
                if column + 1 < columns { best = min(best, distance[index - columns + 1] + 3) }
            }
            distance[index] = best
        }
    }

    // Обратный проход: расстояния от нижних и правых соседей.
    for row in stride(from: rows - 1, through: 0, by: -1) {
        for column in stride(from: columns - 1, through: 0, by: -1) {
            let index = row * columns + column
            var best = distance[index]
            if column + 1 < columns { best = min(best, distance[index + 1] + 4) }
            if row + 1 < rows {
                best = min(best, distance[index + columns] + 3)
                if column + 1 < columns { best = min(best, distance[index + columns + 1] + 3) }
                if column > 0 { best = min(best, distance[index + columns - 1] + 3) }
            }
            distance[index] = best
        }
    }

    var bestIndex = -1
    var bestDistance = -1.0
    for index in distance.indices where distance[index].isFinite {
        if distance[index] > bestDistance {
            bestDistance = distance[index]
            bestIndex = index
        }
    }

    guard bestIndex >= 0 else {
        return InteriorAnalysis(center: bounds.center, depth: 0)
    }

    let row = bestIndex / columns
    let column = bestIndex % columns
    return InteriorAnalysis(
        center: Vec2(
            x: bounds.min.x + Double(column) * step,
            y: bounds.min.y + Double(row) * step
        ),
        depth: bestDistance / 4 * step
    )
}

/// Точка внутри буквы (правило нечётности по всем контурам).
private func isInsideLetter(_ point: Vec2, contours: [[Vec2]]) -> Bool {
    var crossings = 0
    for contour in contours where contour.count >= 3 {
        var j = contour.count - 1
        for i in contour.indices {
            let a = contour[i]
            let b = contour[j]
            if (a.y > point.y) != (b.y > point.y) {
                let t = (point.y - a.y) / (b.y - a.y)
                let x = a.x + t * (b.x - a.x)
                if x > point.x { crossings += 1 }
            }
            j = i
        }
    }
    return crossings % 2 == 1
}

/// Ключ кэша тела буквы.
///
/// В ключ входят все параметры, влияющие на геометрию буквы: символ, шрифт,
/// параметры формы, орнамент (идентификатор и положение), параметры рельефа,
/// уровень качества и положение буквы на столе. Тело буквы кэшируется в
/// мировой системе координат, поэтому положение буквы тоже часть ключа.
struct LetterCacheKey: Sendable, CustomStringConvertible {

    /// Символ буквы.
    var character: Character
    /// PostScript-имя шрифта.
    var fontName: String
    /// Путь к файлу шрифта (пустая строка — системный шрифт).
    var fontPath: String
    /// Высота заглавных (уже с учётом масштаба слова), мм.
    var capHeightMM: Double
    /// Толщина тела, мм.
    var thicknessMM: Double
    /// Расширение штриха, мм.
    var strokeExpansionMM: Double
    /// Нижний фасок, мм.
    var bottomChamferMM: Double
    /// Идентификатор орнамента (`nil` — без орнамента).
    var ornamentID: String?
    /// Явное положение орнамента (`nil` — положение по умолчанию).
    var ornamentPlacement: OrnamentPlacement?
    /// Параметры рельефа (уже с учётом масштаба слова).
    var relief: ReliefSpec
    /// Уровень качества сборки.
    var quality: BuildQuality
    /// Положение буквы на столе, мм.
    var origin: Vec2

    /// Строковое представление ключа — им заполняется кэш.
    public var description: String {
        let placement = ornamentPlacement.map { value -> String in
            String(
                format: "%.4f,%.4f,%.4f,%.4f,%d",
                value.center.x,
                value.center.y,
                value.sizeMM,
                value.rotationDegrees,
                value.mirrored ? 1 : 0
            )
        } ?? "-"

        return String(
            format: "letter:v3|char=%@|font=%@|file=%@|shape=%.4f,%.4f,%.4f,%.4f|orn=%@|place=%@|relief=%@,%.4f,%.4f,%.4f|q=%@,%.4f,%.4f|xy=%.4f,%.4f",
            String(character),
            fontName,
            fontPath.isEmpty ? "-" : fontPath,
            capHeightMM,
            thicknessMM,
            strokeExpansionMM,
            bottomChamferMM,
            ornamentID ?? "-",
            placement,
            relief.mode.rawValue,
            relief.depthMM,
            relief.softnessMM,
            relief.edgeMarginMM,
            quality == .preview ? "preview" : "export",
            quality.levelSetEdgeLengthMM,
            quality.refineToleranceMM,
            origin.x,
            origin.y
        )
    }
}

/// Наибольший выступ тел букв за контуры глифов, мм.
///
/// Тела букв шире контуров: окружность сечения выходит за край штриха. Выступ
/// нужен, чтобы слово вместе с телами помещалось в стол при вписывании.
private func bodyBulgeMM(for project: Project) throws -> Double {
    let glyphs = try shapedGlyphs(
        text: project.text,
        font: project.font,
        capHeightMM: project.shape.capHeightMM,
        letterSpacingMM: project.letterSpacingMM
    )
    var bulge = 0.0
    for item in glyphs where !item.character.isWhitespace {
        let outline = try glyphOutline(
            glyph: item.glyph,
            font: project.font,
            capHeightMM: project.shape.capHeightMM
        )
        bulge = max(bulge, bodyBulgeMM(outline: outline, shape: project.shape))
    }
    return bulge
}

/// Собирает слово из отдельных тел букв.
///
/// Для каждой буквы: контур глифа → тело (`makeLetterBody`) → рельеф
/// орнамента (`applyRelief`), если орнамент задан для этой буквы. Итог —
/// объединение тел в одно.
///
/// Если слово вписано в стол с масштабированием (`fitToPlate`), то высота
/// букв, толщина, скругление и параметры рельефа масштабируются тем же
/// коэффициентом: уменьшенное слово сохраняет пропорции.
///
/// Тела букв кэшируются по ключу параметров буквы (`LetterCacheKey`): если
/// изменился только один орнамент, пересобирается только одна буква.
///
/// - Parameters:
///   - project: модель слова;
///   - ornamentResolver: форма орнамента по идентификатору (элемент
///     библиотеки или путь к файлу);
///   - quality: уровень качества сборки: `preview` — для экрана, `export` —
///     для файла;
///   - cache: кэш тел букв (без него каждая буква собирается заново).
/// - Throws: `GeometryError.notManifold`, если итоговое тело не замкнуто.
public func buildWord(
    _ project: Project,
    ornamentResolver: (String) throws -> OrnamentShape,
    quality: BuildQuality = .export,
    cache: BuildCache? = nil
) throws -> WordBuild {
    // Тела букв шире контуров глифов («надутость» штриха), поэтому при
    // вписывании слова в стол нужен запас под этот выступ. Выступ не зависит
    // от масштаба: и высота буквы, и полуширина штриха масштабируются вместе.
    let bulge = try bodyBulgeMM(for: project)

    let layout = try layoutWord(project, bodyMarginMM: bulge)
    let scale = layout.scale

    let base = project.shape
    let shape = LetterShape(
        capHeightMM: base.capHeightMM * scale,
        thicknessMM: base.thicknessMM * scale,
        strokeExpansionMM: base.strokeExpansionMM * scale,
        bottomChamferMM: base.bottomChamferMM
    )
    let relief = ReliefSpec(
        mode: project.relief.mode,
        depthMM: project.relief.depthMM * scale,
        softnessMM: project.relief.softnessMM * scale,
        edgeMarginMM: project.relief.edgeMarginMM * scale
    )

    // Глифы нужны для контуров: их порядок совпадает с раскладкой слова.
    let glyphs = try shapedGlyphs(
        text: project.text,
        font: project.font,
        capHeightMM: shape.capHeightMM,
        letterSpacingMM: project.letterSpacingMM
    )
    var glyphByIndex: [Int: CGGlyph] = [:]
    for item in glyphs {
        glyphByIndex[item.index] = item.glyph
    }

    var letterMeshes: [TriangleMesh] = []
    for placement in layout.letters {
        guard let glyph = glyphByIndex[placement.index] else { continue }

        var outline = try glyphOutline(
            glyph: glyph,
            font: project.font,
            capHeightMM: shape.capHeightMM
        )
        outline = translated(outline, by: placement.origin)

        let ornamentID = project.ornamentIDs[placement.index]
        // Явное положение задано в единицах проекта — масштабируем вместе
        // со словом. Положение по умолчанию считается по уже масштабированному
        // контуру, поэтому берётся как есть.
        let explicitPlacement = project.ornaments[placement.index].map {
            scaledPlacement($0, by: scale)
        }

        let key = LetterCacheKey(
            character: placement.character,
            fontName: project.font.postScriptName,
            fontPath: project.font.fileURL?.path ?? "",
            capHeightMM: shape.capHeightMM,
            thicknessMM: shape.thicknessMM,
            strokeExpansionMM: shape.strokeExpansionMM,
            bottomChamferMM: shape.bottomChamferMM,
            ornamentID: ornamentID,
            ornamentPlacement: explicitPlacement,
            relief: relief,
            quality: quality,
            origin: placement.origin
        )

        let body: TriangleMesh
        if let cache {
            body = try cache.bodySync(key: key.description) {
                try buildLetterBody(
                    outline: outline,
                    shape: shape,
                    ornamentID: ornamentID,
                    ornamentResolver: ornamentResolver,
                    placement: explicitPlacement,
                    relief: relief,
                    quality: quality
                )
            }
        } else {
            body = try buildLetterBody(
                outline: outline,
                shape: shape,
                ornamentID: ornamentID,
                ornamentResolver: ornamentResolver,
                placement: explicitPlacement,
                relief: relief,
                quality: quality
            )
        }

        letterMeshes.append(body)
    }

    guard !letterMeshes.isEmpty else { throw LayoutError.emptyText }

    let mesh = try merge(letterMeshes)
    let stats = solidStats(mesh)

    return WordBuild(
        mesh: mesh,
        letterMeshes: letterMeshes,
        layout: layout,
        stats: stats
    )
}

/// Тело слова для экспорта: качество `export`.
///
/// Файл должен содержать гладкое и точное тело, поэтому экспорт не
/// использует упрощённое тело превью.
///
/// - Parameters:
///   - project: модель слова;
///   - ornamentResolver: форма орнамента по идентификатору;
///   - cache: кэш тел букв.
/// - Returns: замкнутое тело слова.
public func exportMesh(
    _ project: Project,
    ornamentResolver: (String) throws -> OrnamentShape,
    cache: BuildCache? = nil
) throws -> TriangleMesh {
    try buildWord(
        project,
        ornamentResolver: ornamentResolver,
        quality: .export,
        cache: cache
    ).mesh
}

/// Собирает тело одной буквы: тело по контуру и, если задан орнамент, рельеф.
private func buildLetterBody(
    outline: GlyphOutline,
    shape: LetterShape,
    ornamentID: String?,
    ornamentResolver: (String) throws -> OrnamentShape,
    placement: OrnamentPlacement?,
    relief: ReliefSpec,
    quality: BuildQuality
) throws -> TriangleMesh {
    var body = try makeLetterBody(
        outline,
        shape: shape,
        levelSetEdgeLengthMM: quality.levelSetEdgeLengthMM,
        refineToleranceMM: quality.refineToleranceMM
    )

    guard let ornamentID else { return body }

    let ornament = try ornamentResolver(ornamentID)
    let ornamentPlacement = placement ?? defaultOrnamentPlacement(outline: outline)

    let footprint = try ornamentFootprint(
        outline: outline,
        ornament: ornament,
        placement: ornamentPlacement,
        relief: relief,
        expansionMM: shape.strokeExpansionMM
    )
    guard !footprint.isEmpty else {
        throw GeometryError.emptyOutline
    }

    body = try applyRelief(
        body: body,
        footprint: footprint,
        thicknessMM: shape.thicknessMM,
        relief: relief
    )
    return body
}

// MARK: - Объединение тел

/// Масштабирует положение орнамента вместе со словом.
private func scaledPlacement(_ placement: OrnamentPlacement, by scale: Double) -> OrnamentPlacement {
    OrnamentPlacement(
        center: Vec2(x: placement.center.x * scale, y: placement.center.y * scale),
        sizeMM: placement.sizeMM * scale,
        rotationDegrees: placement.rotationDegrees,
        mirrored: placement.mirrored
    )
}

/// Объединяет тела букв в одно.
///
/// - Throws: `GeometryError.notManifold`, если объединение не удалось.
private func merge(_ meshes: [TriangleMesh]) throws -> TriangleMesh {
    var solid: Manifold<Vec3>?
    for mesh in meshes {
        let part = try manifold(from: mesh)
        solid = solid.map { $0.boolean(.union, with: part) } ?? part
    }

    guard let solid else { throw GeometryError.emptyOutline }
    guard solid.status == nil else { throw GeometryError.notManifold }

    let meshGL = solid.meshGL()
    let indices = meshGL.triangles.flatMap { [UInt32($0.a), UInt32($0.b), UInt32($0.c)] }
    return TriangleMesh(vertices: snapBottom(meshGL.vertices), indices: indices)
}

/// Собирает Manifold из треугольной сетки.
///
/// Помечается `private` намеренно: внутренняя (не `private`) функция, в
/// сигнатуре которой стоит generic-тип `Manifold<Vec3>` из C++-интеропа,
/// заставляет компилятор Swift 6.4.2 падать с «DESERIALIZATION FAILURE».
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

/// Прижимает нижнюю полосу тела к плоскости стола (см. `LetterBody.snapBottom`).
private func snapBottom(_ vertices: [Vec3]) -> [Vec3] {
    vertices.map { vertex in
        guard vertex.z < bottomSnapMM else { return vertex }
        return Vec3(x: vertex.x, y: vertex.y, z: 0)
    }
}

/// Высота полосы, прижимаемой к плоскости стола, мм.
private let bottomSnapMM = 0.01

/// Смещает контур глифа вместе с его габаритами.
private func translated(_ outline: GlyphOutline, by offset: Vec2) -> GlyphOutline {
    guard offset.x != 0 || offset.y != 0 else { return outline }
    let contours = outline.contours.map { contour in
        contour.map { Vec2(x: $0.x + offset.x, y: $0.y + offset.y) }
    }
    let bounds = Rect2(
        min: Vec2(x: outline.bounds.min.x + offset.x, y: outline.bounds.min.y + offset.y),
        max: Vec2(x: outline.bounds.max.x + offset.x, y: outline.bounds.max.y + offset.y)
    )
    return GlyphOutline(contours: contours, bounds: bounds)
}
