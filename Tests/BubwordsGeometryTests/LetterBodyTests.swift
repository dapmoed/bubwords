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

    /// Точная призма по контуру: плоский верх, ровные стенки.
    ///
    /// Нужна для замеров, где форма верхней поверхности не должна «плавать»
    /// вместе с профилем буквы (например, для стенок рельефа).
    static func prismBody(_ outline: GlyphOutline, height: Double) throws -> TriangleMesh {
        let section = try letterSection(outline)
        let solid: Manifold<Vec3> = section.extrude(height: height)
        let mesh = solid.meshGL()
        let indices = mesh.triangles.flatMap { [UInt32($0.a), UInt32($0.b), UInt32($0.c)] }
        return TriangleMesh(vertices: mesh.vertices, indices: indices)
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
    /// «B» — тело «надутого» штриха (уровневое множество).
    static let roundedBBody: TriangleMesh = try! makeLetterBody(roundedBOutline, shape: LetterShape())
    /// «B» — точная призма с плоским верхом (для замеров рельефа).
    static let roundedBPrism: TriangleMesh = try! LetterTestSupport.prismBody(
        roundedBOutline,
        height: LetterShape().thicknessMM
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

    func testBottomFootprintMatchesOutline() throws {
        let outline = LetterFixtures.roundedBOutline
        let mesh = LetterFixtures.roundedBBody
        let stats = solidStats(mesh)

        XCTAssertEqual(stats.bounds.min.z, 0, accuracy: 0.01, "Низ тела на z = 0")
        XCTAssertEqual(
            stats.bounds.max.z,
            LetterShape().thicknessMM,
            accuracy: 0.05,
            "Высота тела равна толщине"
        )

        // Основание буквы — контур шрифта: буква стоит на столе ровно по
        // контуру, а «надутость» живёт выше.
        let bottom = mesh.vertices.filter { $0.z < 0.01 }
        XCTAssertGreaterThan(bottom.count, 0, "У тела должна быть плоская нижняя поверхность")
        XCTAssertEqual(bottom.map(\.x).min() ?? 0, outline.bounds.min.x, accuracy: 0.7, "Основание по X")
        XCTAssertEqual(bottom.map(\.x).max() ?? 0, outline.bounds.max.x, accuracy: 0.7, "Основание по X")
        XCTAssertEqual(bottom.map(\.y).min() ?? 0, outline.bounds.min.y, accuracy: 0.7, "Основание по Y")
        XCTAssertEqual(bottom.map(\.y).max() ?? 0, outline.bounds.max.y, accuracy: 0.7, "Основание по Y")

        // Само тело шире контура: окружность сечения выходит за край штриха.
        XCTAssertGreaterThan(
            stats.bounds.max.x - stats.bounds.min.x,
            outline.bounds.width,
            "Тело должно быть шире контура шрифта"
        )
    }

    // MARK: - Объём

    func testPrismVolumeMatchesSection() throws {
        let outline = LetterFixtures.roundedBOutline
        let section = try letterSection(outline)
        let expected = section.area * LetterShape().thicknessMM
        let volume = abs(solidStats(LetterFixtures.roundedBPrism).volumeMM3)

        XCTAssertGreaterThan(expected, 0)
        XCTAssertEqual(volume, expected, accuracy: expected * 0.005, "Объём призмы отличается от площади сечения × толщины больше чем на 0,5%")
    }

    func testInflatedSectionAddsMaterial() throws {
        let prism = abs(solidStats(LetterFixtures.roundedBPrism).volumeMM3)
        let inflated = abs(solidStats(LetterFixtures.roundedBBody).volumeMM3)

        // «Надутость» окружности даёт материала больше, чем ровная призма по
        // контуру шрифта: окружность выходит за контур штриха.
        XCTAssertGreaterThan(inflated, prism, "Надутое сечение должно давать больше материала")
        XCTAssertLessThan(inflated, prism * 2.5, "Надутость не должна превращать букву в шар")
    }

    // MARK: - Сечение — усечённый круг

    func testSectionIsTruncatedCircle() throws {
        // Прямоугольный штрих: медиальная ось идёт посередине, полуширина
        // штриха постоянна — 6 мм.
        let length = 40.0
        let stripWidth = 12.0
        let thickness = 20.0
        let contour = [
            Vec2(x: 0, y: 0),
            Vec2(x: length, y: 0),
            Vec2(x: length, y: stripWidth),
            Vec2(x: 0, y: stripWidth)
        ]
        let outline = GlyphOutline(
            contours: [contour],
            bounds: Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: length, y: stripWidth))
        )
        let body = try makeLetterBody(outline, shape: LetterShape(thicknessMM: thickness))

        let halfWidth = stripWidth / 2
        let radius = (thickness * thickness + halfWidth * halfWidth) / (2 * thickness)
        let center = thickness - radius

        // 1. Верхняя поверхность лежит на окружности сечения.
        var checked = 0
        var maxError = 0.0
        for vertex in body.vertices
        where vertex.z > 0.5 && vertex.x > 12 && vertex.x < length - 12 {
            let lateral = abs(vertex.y - stripWidth / 2)
            let r = (lateral * lateral + (vertex.z - center) * (vertex.z - center)).squareRoot()
            maxError = max(maxError, abs(r - radius))
            checked += 1
        }
        XCTAssertGreaterThan(checked, 100, "Поверхность должна быть измерена")
        XCTAssertLessThan(maxError, 0.7, "Сечение штриха должно быть окружностью")

        // 2. Высота буквы полная, низ — на столе.
        let stats = solidStats(body)
        XCTAssertEqual(stats.bounds.max.z, thickness, accuracy: 0.05, "Высота буквы")
        XCTAssertEqual(stats.bounds.min.z, 0, accuracy: 0.01, "Низ буквы на столе")

        // 3. Основание — ровно ширина штриха.
        let bottom = body.vertices.filter { $0.z < 0.01 }
        XCTAssertEqual(bottom.map(\.y).min() ?? 0, 0, accuracy: 0.7, "Основание у нижнего края штриха")
        XCTAssertEqual(bottom.map(\.y).max() ?? 0, stripWidth, accuracy: 0.7, "Основание у верхнего края штриха")

        // 4. Круг срезан столом: центр окружности выше стола, а тело шире
        //    штриха — окружность выходит за его контур.
        XCTAssertGreaterThan(center, 0, "Центр окружности выше стола: круг срезан")
        XCTAssertGreaterThan(
            stats.bounds.max.x - stats.bounds.min.x,
            length,
            "Тело должно быть шире штриха"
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

        let body = try makeLetterBody(outline, shape: LetterShape(thicknessMM: 22))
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
            let body = try makeLetterBody(outline, shape: LetterShape(thicknessMM: 22))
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

    func testNegativeThicknessThrows() throws {
        let outline = LetterFixtures.roundedBOutline

        XCTAssertThrowsError(try makeLetterBody(outline, shape: LetterShape(thicknessMM: -1))) { error in
            guard case .invalidParameters(let reason) = error as? GeometryError else {
                return XCTFail("Ожидалась ошибка invalidParameters, получено \(error)")
            }
            XCTAssertFalse(reason.isEmpty, "Причина должна быть объяснена")
        }
    }
}
