import XCTest
import Foundation
import BubwordsCore

/// Вспомогательные данные для проверок пригодности к печати.
enum PrintabilityTestSupport {
    /// Arial Bold — системный шрифт с кириллицей.
    static let font = FontRef(postScriptName: "Arial-BoldMT", fileURL: nil)

    /// Проект по умолчанию: одна буква, обычные толщина и рельеф.
    static func project(
        text: String = "Б",
        capHeightMM: Double = 70,
        thicknessMM: Double = 22,
        reliefDepthMM: Double = 2.5,
        ornamentIndices: [Int] = []
    ) -> Project {
        var ornaments: [Int: OrnamentPlacement] = [:]
        for index in ornamentIndices {
            ornaments[index] = OrnamentPlacement(center: Vec2(x: 0, y: 0), sizeMM: 10)
        }
        return Project(
            text: text,
            font: font,
            shape: LetterShape(
                capHeightMM: capHeightMM,
                thicknessMM: thicknessMM,
                roundnessMM: 8,
                bottomChamferMM: 0
            ),
            relief: ReliefSpec(
                mode: .emboss,
                depthMM: reliefDepthMM,
                softnessMM: 1.0,
                edgeMarginMM: 3.0
            ),
            ornaments: ornaments
        )
    }

    /// Прямоугольный контур (заливка без дырок).
    static func rectangleOutline(min lowerLeft: Vec2, max upperRight: Vec2) -> GlyphOutline {
        let contour = [
            Vec2(x: lowerLeft.x, y: lowerLeft.y),
            Vec2(x: upperRight.x, y: lowerLeft.y),
            Vec2(x: upperRight.x, y: upperRight.y),
            Vec2(x: lowerLeft.x, y: upperRight.y),
        ]
        return GlyphOutline(contours: [contour], bounds: Rect2(min: lowerLeft, max: upperRight))
    }

    /// Прямоугольная рамка заданной толщины (дырка внутри).
    static func frameOutline(
        min lowerLeft: Vec2,
        max upperRight: Vec2,
        strokeMM: Double
    ) -> GlyphOutline {
        let outer = [
            Vec2(x: lowerLeft.x, y: lowerLeft.y),
            Vec2(x: upperRight.x, y: lowerLeft.y),
            Vec2(x: upperRight.x, y: upperRight.y),
            Vec2(x: lowerLeft.x, y: upperRight.y),
        ]
        let inner = [
            Vec2(x: lowerLeft.x + strokeMM, y: lowerLeft.y + strokeMM),
            Vec2(x: upperRight.x - strokeMM, y: lowerLeft.y + strokeMM),
            Vec2(x: upperRight.x - strokeMM, y: upperRight.y - strokeMM),
            Vec2(x: lowerLeft.x + strokeMM, y: upperRight.y - strokeMM),
        ]
        return GlyphOutline(contours: [outer, inner], bounds: Rect2(min: lowerLeft, max: upperRight))
    }

    /// Раздача одного слова с указанными габаритами.
    static func layout(letterBounds: Rect2) -> WordLayout {
        let letters = [
            LetterPlacement(
                index: 0,
                character: "Б",
                origin: Vec2(x: letterBounds.min.x, y: letterBounds.min.y),
                bounds: letterBounds
            )
        ]
        return WordLayout(letters: letters, bounds: letterBounds, scale: 1)
    }

    /// Орнамент из одного прямоугольника.
    static func ornament(center: Vec2, width: Double, height: Double) -> OrnamentShape {
        let halfWidth = width / 2
        let halfHeight = height / 2
        let contour = [
            Vec2(x: center.x - halfWidth, y: center.y - halfHeight),
            Vec2(x: center.x + halfWidth, y: center.y - halfHeight),
            Vec2(x: center.x + halfWidth, y: center.y + halfHeight),
            Vec2(x: center.x - halfWidth, y: center.y + halfHeight),
        ]
        return OrnamentShape(contours: [contour], bounds: bounds(of: [contour]))
    }

    /// Орнамент из нескольких вертикальных полос.
    static func bars(
        centersX: [Double],
        centerY: Double,
        width: Double,
        height: Double
    ) -> OrnamentShape {
        let contours = centersX.map { centerX -> [Vec2] in
            let halfWidth = width / 2
            let halfHeight = height / 2
            return [
                Vec2(x: centerX - halfWidth, y: centerY - halfHeight),
                Vec2(x: centerX + halfWidth, y: centerY - halfHeight),
                Vec2(x: centerX + halfWidth, y: centerY + halfHeight),
                Vec2(x: centerX - halfWidth, y: centerY + halfHeight),
            ]
        }
        return OrnamentShape(contours: contours, bounds: bounds(of: contours))
    }

    /// Габариты набора контуров.
    static func bounds(of contours: [[Vec2]]) -> Rect2 {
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
        return Rect2(min: minimum, max: maximum)
    }
}

final class PrintabilityTests: XCTestCase {

    // MARK: - Слово не помещается на стол

    func testWideWordWarns() throws {
        let project = PrintabilityTestSupport.project(text: "ПРИВЕТ", capHeightMM: 200)
        let layout = try layoutWord(project)

        let warnings = printabilityWarnings(
            project: project,
            layout: layout,
            outlines: [],
            ornaments: [:],
            footprints: [:]
        )

        guard let warning = warnings.first(where: { warning in
            if case .doesNotFitPlate = warning { return true }
            return false
        }) else {
            return XCTFail("Слово шире стола должно давать предупреждение doesNotFitPlate")
        }
        guard case let .doesNotFitPlate(needed, plate) = warning else {
            return XCTFail("Ожидалось doesNotFitPlate")
        }

        XCTAssertEqual(needed.x, layout.bounds.width, accuracy: 0.001)
        XCTAssertEqual(needed.y, layout.bounds.height, accuracy: 0.001)
        XCTAssertGreaterThan(needed.x, 256, "Слово должно быть шире стола")
        XCTAssertEqual(plate.x, 256, accuracy: 0.001)
        XCTAssertEqual(plate.y, 256, accuracy: 0.001)
    }

    // MARK: - Модель выше стола

    func testTallLetterWarns() throws {
        let project = PrintabilityTestSupport.project(text: "Б", thicknessMM: 300, reliefDepthMM: 0)
        let layout = try layoutWord(project)

        let warnings = printabilityWarnings(
            project: project,
            layout: layout,
            outlines: [],
            ornaments: [:],
            footprints: [:]
        )

        guard let warning = warnings.first(where: { warning in
            if case .tooTall = warning { return true }
            return false
        }) else {
            return XCTFail("Высота 300 мм должна давать предупреждение tooTall")
        }
        guard case let .tooTall(needed, limit) = warning else {
            return XCTFail("Ожидалось tooTall")
        }

        XCTAssertEqual(needed, 300, accuracy: 0.001)
        XCTAssertEqual(limit, 256, accuracy: 0.001)
    }

    // MARK: - Орнамент целиком вне буквы

    func testEmptyOrnamentWarns() throws {
        let letterBounds = Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 40, y: 70))
        let layout = PrintabilityTestSupport.layout(letterBounds: letterBounds)
        let outline = PrintabilityTestSupport.rectangleOutline(
            min: letterBounds.min,
            max: letterBounds.max
        )
        let project = PrintabilityTestSupport.project(ornamentIndices: [0])

        // Орнамент целиком за пределами буквы.
        let ornament = PrintabilityTestSupport.ornament(
            center: Vec2(x: letterBounds.max.x + 60, y: letterBounds.center.y),
            width: 10,
            height: 10
        )

        let warnings = printabilityWarnings(
            project: project,
            layout: layout,
            outlines: [outline],
            ornaments: [0: ornament],
            footprints: [:]
        )

        XCTAssertTrue(
            warnings.contains(.ornamentEmpty(letterIndex: 0)),
            "Орнамент вне буквы должен давать ornamentEmpty, получено: \(warnings)"
        )
    }

    // MARK: - Тонкие детали орнамента

    func testThinOrnamentWarns() throws {
        let letterBounds = Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 40, y: 70))
        let layout = PrintabilityTestSupport.layout(letterBounds: letterBounds)
        let outline = PrintabilityTestSupport.rectangleOutline(
            min: letterBounds.min,
            max: letterBounds.max
        )
        let project = PrintabilityTestSupport.project(ornamentIndices: [0])

        func warnings(forOrnament ornament: OrnamentShape) -> [PrintWarning] {
            printabilityWarnings(
                project: project,
                layout: layout,
                outlines: [outline],
                ornaments: [0: ornament],
                footprints: [0: ornament.contours]
            )
        }

        let thin = PrintabilityTestSupport.bars(
            centersX: [12, 20, 28],
            centerY: 35,
            width: 0.6,
            height: 12
        )
        let thick = PrintabilityTestSupport.bars(
            centersX: [12, 20, 28],
            centerY: 35,
            width: 2.0,
            height: 12
        )

        let thinWarnings = warnings(forOrnament: thin)
        XCTAssertTrue(
            thinWarnings.contains { warning in
                if case .ornamentThinFeatures = warning { return true }
                return false
            },
            "Полосы 0,6 мм должны давать ornamentThinFeatures, получено: \(thinWarnings)"
        )

        let thickWarnings = warnings(forOrnament: thick)
        XCTAssertFalse(
            thickWarnings.contains { warning in
                if case .ornamentThinFeatures = warning { return true }
                return false
            },
            "Полосы 2 мм не должны давать ornamentThinFeatures, получено: \(thickWarnings)"
        )
        XCTAssertTrue(thickWarnings.isEmpty, "С полосами 2 мм предупреждений быть не должно: \(thickWarnings)")
    }

    // MARK: - Орнамент выступает за букву

    func testOrnamentOutsideLetterWarns() throws {
        let letterBounds = Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 40, y: 70))
        let layout = PrintabilityTestSupport.layout(letterBounds: letterBounds)
        let outline = PrintabilityTestSupport.rectangleOutline(
            min: letterBounds.min,
            max: letterBounds.max
        )
        let project = PrintabilityTestSupport.project(ornamentIndices: [0])

        // Квадрат 20 × 20, из которого четверть вне буквы.
        let ornament = PrintabilityTestSupport.ornament(
            center: Vec2(x: letterBounds.max.x - 5, y: 35),
            width: 20,
            height: 20
        )

        let warnings = printabilityWarnings(
            project: project,
            layout: layout,
            outlines: [outline],
            ornaments: [0: ornament],
            footprints: [:]
        )

        XCTAssertTrue(
            warnings.contains(.ornamentOutsideLetter(letterIndex: 0)),
            "Выступающий орнамент должен давать ornamentOutsideLetter, получено: \(warnings)"
        )
        XCTAssertFalse(
            warnings.contains(.ornamentEmpty(letterIndex: 0)),
            "Частично попавший орнамент не считается пустым: \(warnings)"
        )
    }

    // MARK: - Мелкий рельеф

    func testShallowReliefWarns() throws {
        let letterBounds = Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 40, y: 70))
        let layout = PrintabilityTestSupport.layout(letterBounds: letterBounds)
        let outline = PrintabilityTestSupport.rectangleOutline(
            min: letterBounds.min,
            max: letterBounds.max
        )
        let ornament = PrintabilityTestSupport.ornament(center: Vec2(x: 20, y: 35), width: 10, height: 10)

        func warnings(reliefDepthMM: Double) -> [PrintWarning] {
            let project = PrintabilityTestSupport.project(
                reliefDepthMM: reliefDepthMM,
                ornamentIndices: [0]
            )
            return printabilityWarnings(
                project: project,
                layout: layout,
                outlines: [outline],
                ornaments: [0: ornament],
                footprints: [0: ornament.contours]
            )
        }

        let shallow = warnings(reliefDepthMM: 0.2)
        XCTAssertTrue(
            shallow.contains(.reliefShallow(letterIndex: 0, depthMM: 0.2)),
            "Рельеф 0,2 мм должен давать reliefShallow, получено: \(shallow)"
        )

        let deep = warnings(reliefDepthMM: 2.5)
        XCTAssertFalse(
            deep.contains { warning in
                if case .reliefShallow = warning { return true }
                return false
            },
            "Рельеф 2,5 мм не должен давать reliefShallow, получено: \(deep)"
        )
    }

    // MARK: - Тонкий штрих буквы

    func testThinStrokeWarns() throws {
        let letterBounds = Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 20, y: 10))
        let layout = PrintabilityTestSupport.layout(letterBounds: letterBounds)
        let project = PrintabilityTestSupport.project()

        let thinStroke = PrintabilityTestSupport.frameOutline(
            min: letterBounds.min,
            max: letterBounds.max,
            strokeMM: 0.8
        )
        let thickStroke = PrintabilityTestSupport.rectangleOutline(
            min: letterBounds.min,
            max: letterBounds.max
        )

        let thinWarnings = printabilityWarnings(
            project: project,
            layout: layout,
            outlines: [thinStroke],
            ornaments: [:],
            footprints: [:]
        )
        XCTAssertTrue(
            thinWarnings.contains { warning in
                if case .strokeTooThin = warning { return true }
                return false
            },
            "Штрих 0,8 мм должен давать strokeTooThin, получено: \(thinWarnings)"
        )

        let thickWarnings = printabilityWarnings(
            project: project,
            layout: layout,
            outlines: [thickStroke],
            ornaments: [:],
            footprints: [:]
        )
        XCTAssertFalse(
            thickWarnings.contains { warning in
                if case .strokeTooThin = warning { return true }
                return false
            },
            "Плотная буква не должна давать strokeTooThin, получено: \(thickWarnings)"
        )
    }

    // MARK: - Сообщения

    func testMessagesAreRussianAndNonEmpty() {
        let warnings: [PrintWarning] = [
            .doesNotFitPlate(
                needed: Vec2(x: 300, y: 80),
                plate: Vec2(x: 256, y: 256)
            ),
            .tooTall(neededMM: 300, limitMM: 256),
            .ornamentEmpty(letterIndex: 0),
            .ornamentThinFeatures(letterIndex: 1, minWidthMM: 0.6),
            .ornamentOutsideLetter(letterIndex: 2),
            .reliefShallow(letterIndex: 3, depthMM: 0.2),
            .strokeTooThin(letterIndex: 4, minStrokeMM: 0.8),
        ]

        for warning in warnings {
            let text = message(for: warning)
            XCTAssertFalse(text.isEmpty, "Сообщение для \(warning) не должно быть пустым")
            let hasCyrillic = text.unicodeScalars.contains { scalar in
                (0x0400...0x04FF).contains(scalar.value)
            }
            XCTAssertTrue(hasCyrillic, "Сообщение для \(warning) должно быть на русском: «\(text)»")
        }
    }
}
