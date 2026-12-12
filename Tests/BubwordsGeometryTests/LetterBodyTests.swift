import XCTest
import Foundation
import BubwordsCore
@testable import BubwordsGeometry
import Manifold3D

/// Общие помощники тестов тела буквы.
enum LetterTestSupport {
    /// Arial Rounded Bold — системный шрифт без кириллицы.
    static let roundedBold = FontRef(postScriptName: "ArialRoundedMTBold", fileURL: nil)
    /// Arial Bold — системный шрифт с кириллицей.
    static let cyrillicBold = FontRef(postScriptName: "Arial-BoldMT", fileURL: nil)
    /// Helvetica Bold — системный шрифт с кириллицей.
    static let helveticaBold = FontRef(postScriptName: "Helvetica-Bold", fileURL: nil)

    /// Контур символа (по умолчанию — высота заглавных 70 мм).
    static func outline(
        of character: Character,
        font: FontRef = roundedBold,
        capHeightMM: Double = 70
    ) throws -> GlyphOutline {
        let shaped = try shape(text: String(character), font: font, capHeightMM: capHeightMM)
        let glyph = try XCTUnwrap(shaped.first?.glyph, "Символ \(character) не раскладывается")
        return try glyphOutline(glyph: glyph, font: font, capHeightMM: capHeightMM)
    }

    /// Окружность как замкнутый контур (против часовой стрелки).
    static func circleContour(center: Vec2, radius: Double, segments: Int = 128) -> [Vec2] {
        (0..<segments).map { index in
            let angle = Double(index) / Double(segments) * 2 * .pi
            return Vec2(
                x: center.x + radius * cos(angle),
                y: center.y + radius * sin(angle)
            )
        }
    }
}

/// Дорогие тела считаются один раз на набор тестов.
enum LetterFixtures {
    static let roundedBOutline: GlyphOutline = try! LetterTestSupport.outline(of: "B")
    /// «B» со скруглением 8 мм (уровневое множество).
    static let roundedBBody: TriangleMesh = try! makeLetterBody(roundedBOutline, shape: LetterShape())
    /// «B» без скругления — точная призма.
    static let roundedBPrism: TriangleMesh = try! makeLetterBody(
        roundedBOutline,
        shape: LetterShape(roundnessMM: 0)
    )
}

final class LetterBodyTests: XCTestCase {

    // MARK: - Замкнутость

    func testBodyIsClosedAndManifold() throws {
        let stats = solidStats(LetterFixtures.roundedBBody)
        XCTAssertTrue(stats.isClosed, "Тело буквы должно быть замкнутым")
        XCTAssertGreaterThan(stats.triangleCount, 0)

        // makeLetterBody бросает GeometryError.notManifold при несвязном теле —
        // сам факт построения фикстуры означает, что статус Manifold «ок».
        XCTAssertNoThrow(
            try makeLetterBody(
                LetterFixtures.roundedBOutline,
                shape: LetterShape()
            )
        )
    }

    // MARK: - Габариты

    func testBodyBoundsMatchOutline() throws {
        let outline = LetterFixtures.roundedBOutline
        let stats = solidStats(LetterFixtures.roundedBBody)

        XCTAssertEqual(stats.bounds.max.x - stats.bounds.min.x, outline.bounds.width, accuracy: 0.05, "Габарит по X")
        XCTAssertEqual(stats.bounds.max.y - stats.bounds.min.y, outline.bounds.height, accuracy: 0.05, "Габарит по Y")
        XCTAssertEqual(stats.bounds.min.z, 0, accuracy: 0.01, "Низ тела на z = 0")
        XCTAssertEqual(stats.bounds.max.z, 22, accuracy: 0.01, "Высота тела равна толщине")
    }

    // MARK: - Объём

    func testZeroRoundnessGivesPrism() throws {
        let outline = LetterFixtures.roundedBOutline
        let section = try letterSection(outline)
        let expected = section.area * 22
        let volume = abs(solidStats(LetterFixtures.roundedBPrism).volumeMM3)

        XCTAssertGreaterThan(expected, 0)
        XCTAssertEqual(volume, expected, accuracy: expected * 0.005, "Объём призмы отличается от площади сечения × толщины больше чем на 0,5%")
    }

    func testRoundnessRemovesMaterial() throws {
        let prism = abs(solidStats(LetterFixtures.roundedBPrism).volumeMM3)
        let rounded = abs(solidStats(LetterFixtures.roundedBBody).volumeMM3)

        XCTAssertLessThan(rounded, prism, "Скругление должно убрать материал")
        XCTAssertGreaterThan(rounded, prism * 0.5, "Скругление не должно убрать больше половины материала")
    }

    // MARK: - Плоский низ

    func testTopIsDomeWithoutFlatPlate() throws {
        let outline = LetterFixtures.roundedBOutline
        let shape = LetterShape()
        let mesh = LetterFixtures.roundedBBody
        let profile = domeProfile(outline: outline, shape: shape)

        // Расстояние считается так же, как при построении тела, иначе у
        // края буквы значения не совпадут.
        let distance = ContourDistance(
            contours: outline.contours,
            cell: max(16.0, profile.radiusMM + 6.0),
            maxDistance: profile.radiusMM + 1.0
        )

        // 1. Верх поверхности совпадает с профилем купола. У самого края
        //    буквы стоит вертикальная стенка — её точки не лежат наверху,
        //    поэтому они не проверяются.
        var checked = 0
        var maxError = 0.0
        for vertex in mesh.vertices where vertex.z > 0.5 {
            let d = distance.distance(vertex.x, vertex.y)
            guard d >= 1.0 else { continue }
            let expected = profile.height(distance: d)
            maxError = max(maxError, abs(vertex.z - expected))
            checked += 1
        }
        XCTAssertGreaterThan(checked, 100, "Поверхность должна быть измерена")
        XCTAssertLessThan(maxError, 1.2, "Верх должен следовать профилю купола")

        // 2. У самого края буквы тело низкое: там только стенка.
        let wall = shape.thicknessMM * DomeProfile.wallFraction
        var edgeHeights: [Double] = []
        for vertex in mesh.vertices {
            let d = distance.distance(vertex.x, vertex.y)
            guard d >= -0.2, d <= 0.2 else { continue }
            edgeHeights.append(vertex.z)
        }
        XCTAssertGreaterThan(edgeHeights.count, 50, "Край буквы должен быть измерен")
        let maxEdge = edgeHeights.max() ?? 0
        XCTAssertLessThan(maxEdge, wall + 1.5, "У края буквы не должно быть плоской площадки")

        // 3. Плоской верхней площадки нет: полная высота достигается лишь в
        //    небольшой области вокруг вершины, а не по всей ширине штриха.
        let top = mesh.vertices.filter { $0.z > shape.thicknessMM - 0.5 }
        let share = Double(top.count) / Double(max(mesh.vertices.count, 1))
        let stats = solidStats(mesh)
        print(String(
            format: "ЗАМЕР КУПОЛА: радиус %.2f мм, высота %.2f мм, доля вершины %.3f, объём %.1f мм³",
            profile.radiusMM, shape.thicknessMM, share, stats.volumeMM3
        ))
        XCTAssertLessThan(share, 0.02, "Плоской верхней площадки быть не должно")

        // 4. Полная высота достигается в вершине.
        XCTAssertEqual(
            stats.bounds.max.z,
            shape.thicknessMM,
            accuracy: 0.6,
            "Высота буквы должна быть полной"
        )
    }

    func testBottomIsFlat() throws {
        let mesh = LetterFixtures.roundedBBody
        let bottom = mesh.vertices.filter { $0.z < 0.01 }
        XCTAssertGreaterThan(bottom.count, 0, "У тела должна быть плоская нижняя поверхность")

        for vertex in bottom {
            XCTAssertEqual(vertex.z, 0, accuracy: 0.001, "Вершина низа должна лежать на z = 0")
        }

        let lowest = mesh.vertices.map(\.z).min() ?? 0
        XCTAssertGreaterThanOrEqual(lowest, -0.001, "Тело не должно уходить ниже z = −0,001")
    }

    // MARK: - Купол вместо плоской верхней площадки

    func testFullDomeHasNoFlatTop() throws {
        let mesh = LetterFixtures.roundedBBody
        var maxUpwardArea = 0.0

        for triangle in 0..<(mesh.indices.count / 3) {
            let base = triangle * 3
            let a = mesh.vertices[Int(mesh.indices[base])]
            let b = mesh.vertices[Int(mesh.indices[base + 1])]
            let c = mesh.vertices[Int(mesh.indices[base + 2])]

            let ux = b.x - a.x
            let uy = b.y - a.y
            let uz = b.z - a.z
            let vx = c.x - a.x
            let vy = c.y - a.y
            let vz = c.z - a.z
            var nx = uy * vz - uz * vy
            var ny = uz * vx - ux * vz
            var nz = ux * vy - uy * vx
            let length = (nx * nx + ny * ny + nz * nz).squareRoot()
            guard length > 0 else { continue }
            nz /= length
            guard nz > 0.999 else { continue }
            maxUpwardArea = max(maxUpwardArea, length / 2)
        }

        XCTAssertLessThan(maxUpwardArea, 1.0, "Плоских верхних граней быть не должно")
        XCTAssertTrue(solidStats(mesh).isClosed, "Тело должно остаться замкнутым")
    }

    // MARK: - Пересекающиеся контуры

    func testOverlappingContoursStayOneSolid() throws {
        let radius = 10.0
        let centerA = Vec2(x: 0, y: 0)
        let centerB = Vec2(x: 10, y: 0)
        let contours = [
            LetterTestSupport.circleContour(center: centerA, radius: radius),
            LetterTestSupport.circleContour(center: centerB, radius: radius)
        ]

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
        let outline = GlyphOutline(contours: contours, bounds: Rect2(min: minimum, max: maximum))

        // Площадь объединения двух кругов радиуса 10 мм с расстоянием между
        // центрами 10 мм.
        let overlap = 2 * radius * radius * acos(0.5) - 5 * (4 * radius * radius - 100).squareRoot()
        let expectedUnion = 2 * .pi * radius * radius - overlap

        let section = try letterSection(outline)
        XCTAssertEqual(abs(section.area), expectedUnion, accuracy: expectedUnion * 0.005, "Площадь объединения")

        // Правило `evenOdd` даёт симметрическую разность — объединение
        // получается именно при `nonZero` (значение по умолчанию).
        let evenOdd = try letterSection(outline, fillRule: .evenOdd)
        XCTAssertLessThan(abs(evenOdd.area), abs(section.area), "evenOdd не должен давать объединение")

        let body = try makeLetterBody(outline, shape: LetterShape(thicknessMM: 22, roundnessMM: 8))
        XCTAssertTrue(solidStats(body).isClosed, "Тело должно быть замкнутым")
    }

    // MARK: - Несколько шрифтов

    func testSeveralFonts() throws {
        // Arial Rounded Bold не содержит кириллицы, поэтому для него берётся
        // латинская «B», для остальных шрифтов — кириллическая «Б».
        let cases: [(Character, FontRef)] = [
            ("B", LetterTestSupport.roundedBold),
            ("Б", LetterTestSupport.cyrillicBold),
            ("Б", LetterTestSupport.helveticaBold)
        ]

        for (character, font) in cases {
            let outline = try LetterTestSupport.outline(of: character, font: font)
            let body = try makeLetterBody(outline, shape: LetterShape(thicknessMM: 22, roundnessMM: 8))
            let stats = solidStats(body)

            XCTAssertTrue(stats.isClosed, "Тело «\(character)» (\(font.postScriptName)) должно быть замкнутым")
            XCTAssertEqual(stats.bounds.max.z - stats.bounds.min.z, 22, accuracy: 0.01, "Высота тела «\(character)»")
            XCTAssertEqual(stats.bounds.min.z, 0, accuracy: 0.01, "Низ тела «\(character)»")
        }
    }

    // MARK: - Ошибки

    func testEmptyOutlineThrows() throws {
        let empty = GlyphOutline(contours: [], bounds: Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 0, y: 0)))

        XCTAssertThrowsError(try letterSection(empty)) { error in
            XCTAssertEqual(error as? GeometryError, .emptyOutline)
        }
        XCTAssertThrowsError(try makeLetterBody(empty, shape: LetterShape())) { error in
            XCTAssertEqual(error as? GeometryError, .emptyOutline)
        }
    }

    func testNegativeRoundnessThrows() throws {
        let outline = LetterFixtures.roundedBOutline

        XCTAssertThrowsError(try makeLetterBody(outline, shape: LetterShape(roundnessMM: -1))) { error in
            guard case .invalidParameters(let reason) = error as? GeometryError else {
                return XCTFail("Ожидалась ошибка invalidParameters, получено \(error)")
            }
            XCTAssertFalse(reason.isEmpty, "Причина должна быть объяснена")
        }
    }
}
