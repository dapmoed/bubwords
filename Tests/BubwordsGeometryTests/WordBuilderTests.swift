import XCTest
import Foundation
import BubwordsCore
@testable import BubwordsGeometry

/// Тесты сборки слова из отдельных тел букв.
final class WordBuilderTests: XCTestCase {

    /// Шрифт с кириллицей (Arial Bold).
    static let font = FontRef(postScriptName: "Arial-BoldMT", fileURL: nil)

    /// Круглый орнамент.
    func disc(radius: Double) -> OrnamentShape {
        OrnamentShape(
            contours: [LetterTestSupport.circleContour(center: Vec2(x: 0, y: 0), radius: radius)],
            bounds: Rect2(
                min: Vec2(x: -radius, y: -radius),
                max: Vec2(x: radius, y: radius)
            )
        )
    }

    /// Квадратный орнамент.
    func square(side: Double) -> OrnamentShape {
        let half = side / 2
        let contour: [Vec2] = [
            Vec2(x: -half, y: -half),
            Vec2(x: half, y: -half),
            Vec2(x: half, y: half),
            Vec2(x: -half, y: half)
        ]
        return OrnamentShape(
            contours: [contour],
            bounds: Rect2(
                min: Vec2(x: -half, y: -half),
                max: Vec2(x: half, y: half)
            )
        )
    }

    /// Орнаменты по идентификатору: «disc» — круг, «square» — квадрат.
    func resolver(_ id: String) throws -> OrnamentShape {
        switch id {
        case "disc":
            return disc(radius: 12)
        case "square":
            return square(side: 20)
        default:
            throw GeometryError.invalidParameters("Неизвестный орнамент «\(id)»")
        }
    }

    /// Модель проекта для проверки.
    func project(
        _ text: String,
        letterSpacingMM: Double = 0,
        fitToPlate: Bool = false,
        capHeightMM: Double = 70,
        relief: ReliefSpec = ReliefSpec(),
        ornamentIDs: [Int: String] = [:],
        ornaments: [Int: OrnamentPlacement] = [:]
    ) -> Project {
        Project(
            text: text,
            font: WordBuilderTests.font,
            shape: LetterShape(capHeightMM: capHeightMM),
            letterSpacingMM: letterSpacingMM,
            relief: relief,
            ornaments: ornaments,
            ornamentIDs: ornamentIDs,
            fitToPlate: fitToPlate
        )
    }

    /// Положение орнамента на вертикальном штрихе буквы «О» (в центре буквы — дырка).
    func strokePlacement(sizeMM: Double) throws -> OrnamentPlacement {
        let outline = try LetterTestSupport.outline(
            of: "О",
            font: LetterTestSupport.cyrillicBold,
            capHeightMM: 70
        )
        return OrnamentPlacement(
            center: Vec2(x: -0.4 * outline.bounds.width, y: 0),
            sizeMM: sizeMM
        )
    }

    // MARK: - Слово целиком

    func testCyrillicWordBuildsClosed() throws {
        let build = try buildWord(project("СЛОВО"), ornamentResolver: resolver)

        XCTAssertEqual(build.letterMeshes.count, 5, "В слове «СЛОВО» должно быть пять букв")
        XCTAssertTrue(build.stats.isClosed, "Итоговое тело слова должно быть замкнутым")
        XCTAssertGreaterThan(build.stats.triangleCount, 0)
        XCTAssertGreaterThan(build.stats.volumeMM3, 0, "Объём слова должен быть положительным")

        for (index, mesh) in build.letterMeshes.enumerated() {
            XCTAssertTrue(
                solidStats(mesh).isClosed,
                "Тело буквы \(index) должно быть замкнутым"
            )
        }

        print(String(
            format: "ЗАМЕР СБОРКИ «СЛОВО»: треугольников %d, вершин %d, объём %.1f мм³, замкнуто: %@",
            build.stats.triangleCount,
            build.stats.vertexCount,
            build.stats.volumeMM3,
            build.stats.isClosed ? "да" : "нет"
        ))
        print(String(
            format: "ЗАМЕР ГАБАРИТОВ «СЛОВО»: x %.2f..%.2f, y %.2f..%.2f, z %.2f..%.2f",
            build.stats.bounds.min.x, build.stats.bounds.max.x,
            build.stats.bounds.min.y, build.stats.bounds.max.y,
            build.stats.bounds.min.z, build.stats.bounds.max.z
        ))
    }

    // MARK: - Орнамент на каждой букве

    func testEachLetterGetsOwnOrnament() throws {
        // Орнаменты разные по форме и по размеру: первый занимает всю
        // букву, второй — только её штрих.
        let stroke = try strokePlacement(sizeMM: 12)
        let whole = OrnamentPlacement(center: Vec2(x: 0, y: 0), sizeMM: 60)
        let model = project(
            "О О",
            relief: ReliefSpec(mode: .emboss, depthMM: 3.0, softnessMM: 1.0, edgeMarginMM: 3.0),
            ornamentIDs: [0: "disc", 2: "square"],
            ornaments: [0: whole, 2: stroke]
        )

        let build = try buildWord(model, ornamentResolver: resolver)
        XCTAssertEqual(build.letterMeshes.count, 2)

        let first = abs(solidStats(build.letterMeshes[0]).volumeMM3)
        let second = abs(solidStats(build.letterMeshes[1]).volumeMM3)
        let difference = abs(first - second) / max(first, second)

        XCTAssertGreaterThan(
            difference,
            0.01,
            "Объёмы букв с разными орнаментами должны различаться больше чем на 1%"
        )

        print(String(
            format: "ЗАМЕР ОРНАМЕНТОВ: буква 1 %.1f мм³, буква 2 %.1f мм³, разница %.2f %%",
            first, second, difference * 100
        ))
    }

    func testSameOrnamentOnDifferentLettersIsIdentical() throws {
        let placement = try strokePlacement(sizeMM: 26)
        let model = project(
            "О О",
            relief: ReliefSpec(mode: .emboss, depthMM: 3.0, softnessMM: 1.0, edgeMarginMM: 3.0),
            ornamentIDs: [0: "disc", 2: "disc"],
            ornaments: [0: placement, 2: placement]
        )

        let build = try buildWord(model, ornamentResolver: resolver)
        XCTAssertEqual(build.letterMeshes.count, 2)

        let first = abs(solidStats(build.letterMeshes[0]).volumeMM3)
        let second = abs(solidStats(build.letterMeshes[1]).volumeMM3)

        XCTAssertEqual(
            first,
            second,
            accuracy: first * 0.0001,
            "Одинаковый орнамент на одинаковых буквах должен давать одинаковый объём"
        )

        print(String(
            format: "ЗАМЕР ОДИНАКОВЫХ ОРНАМЕНТОВ: буква 1 %.3f мм³, буква 2 %.3f мм³",
            first, second
        ))
    }

    // MARK: - Положение орнамента по умолчанию

    func testDefaultOrnamentPlacementLandsOnLetter() throws {
        // У круглой буквы «О» середина габаритов пуста — орнамент без явного
        // положения должен встать на штрих, а не в дырку.
        let model = project(
            "О",
            relief: ReliefSpec(mode: .emboss, depthMM: 3.0, softnessMM: 1.0, edgeMarginMM: 3.0),
            ornamentIDs: [0: "disc"]
        )

        let build = try buildWord(model, ornamentResolver: resolver)
        XCTAssertEqual(build.letterMeshes.count, 1)

        let plain = try buildWord(project("О"), ornamentResolver: resolver)
        let withOrnament = abs(solidStats(build.letterMeshes[0]).volumeMM3)
        let without = abs(solidStats(plain.letterMeshes[0]).volumeMM3)

        XCTAssertGreaterThan(
            withOrnament,
            without,
            "Рельеф по умолчанию должен попадать на букву и добавлять объём"
        )
    }

    // MARK: - Ключ кэша

    func testCacheKeyDescriptionIsFormed() throws {
        // Ключ кэша собирается строкой формата: если число подстановок
        // разойдётся с числом аргументов, `String(format:)` читает мусор из
        // стека и приложение падает. Тест ловит это на сборке.
        let key = LetterCacheKey(
            character: "Б",
            fontName: "Comfortaa-Bold",
            fontPath: "",
            capHeightMM: 70,
            thicknessMM: 13,
            strokeExpansionMM: 4,
            bottomChamferMM: 0,
            ornamentID: nil,
            ornamentPlacement: nil,
            relief: ReliefSpec(),
            quality: .preview,
            origin: Vec2(x: 1, y: 2)
        )

        let description = key.description
        XCTAssertTrue(description.contains("char=Б"), "Ключ должен содержать символ")
        XCTAssertTrue(description.contains("Comfortaa-Bold"), "Ключ должен содержать шрифт")
        XCTAssertTrue(description.contains("shape=70.0000,13.0000,4.0000,0.0000"), "Ключ должен содержать форму")
        XCTAssertTrue(description.contains("xy=1.0000,2.0000"), "Ключ должен содержать положение")
    }

    // MARK: - Габариты слова

    func testWordBoundsFitPlate() throws {
        let build = try buildWord(project("ТЕСТ"), ornamentResolver: resolver)

        XCTAssertGreaterThanOrEqual(build.stats.bounds.min.x, -128, "Слово должно помещаться в стол по X")
        XCTAssertLessThanOrEqual(build.stats.bounds.max.x, 128, "Слово должно помещаться в стол по X")
        XCTAssertGreaterThanOrEqual(build.stats.bounds.min.y, -128, "Слово должно помещаться в стол по Y")
        XCTAssertLessThanOrEqual(build.stats.bounds.max.y, 128, "Слово должно помещаться в стол по Y")
        XCTAssertEqual(build.stats.bounds.min.z, 0, accuracy: 0.01, "Низ букв должен лежать на столе")
        XCTAssertEqual(
            build.stats.bounds.max.z,
            LetterShape().thicknessMM,
            accuracy: 0.01,
            "Высота букв равна толщине"
        )
    }

    // MARK: - Слишком широкое слово

    func testTooWideWordThrowsOrWarns() throws {
        let text = "АБВГДЕЖЗИКЛМ"
        let model = project(text, fitToPlate: false)

        let layout = try layoutWord(model)
        XCTAssertGreaterThan(layout.bounds.width, 256, "Слово из 12 букв должно быть шире стола")

        // Сборка не прерывается: предупреждение о выходе за стол появится в Задаче 8.
        let build = try buildWord(model, ornamentResolver: resolver)
        XCTAssertEqual(build.letterMeshes.count, 12)
        XCTAssertTrue(build.stats.isClosed)

        print(String(
            format: "ЗАМЕР ШИРОКОГО СЛОВА: ширина %.1f мм (стол 256 мм), треугольников %d",
            layout.bounds.width,
            build.stats.triangleCount
        ))
    }
}
