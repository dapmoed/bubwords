import XCTest
import Foundation
import BubwordsCore

/// Проверки правил расстановки орнаментов на букве.
final class PlacementTests: XCTestCase {

    // MARK: - Вспомогательные фигуры

    /// Прямоугольный контур буквы заданного размера, мм.
    private func letterOutline(width: Double, height: Double) -> GlyphOutline {
        let contours = [[
            Vec2(x: 0, y: 0),
            Vec2(x: width, y: 0),
            Vec2(x: width, y: height),
            Vec2(x: 0, y: height)
        ]]
        return GlyphOutline(
            contours: contours,
            bounds: Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: width, y: height))
        )
    }

    /// Квадратный орнамент заданного размера, мм.
    private func squareOrnament(size: Double) -> OrnamentShape {
        let contours = [[
            Vec2(x: -size / 2, y: -size / 2),
            Vec2(x: size / 2, y: -size / 2),
            Vec2(x: size / 2, y: size / 2),
            Vec2(x: -size / 2, y: size / 2)
        ]]
        return OrnamentShape(
            contours: contours,
            bounds: Rect2(
                min: Vec2(x: -size / 2, y: -size / 2),
                max: Vec2(x: size / 2, y: size / 2)
            )
        )
    }

    /// Проект с одной буквой и назначенным орнаментом.
    private func project(placement: OrnamentPlacement) -> Project {
        Project(
            text: "A",
            font: FontRef(postScriptName: "Arial-BoldMT"),
            ornaments: [0: placement],
            ornamentIDs: [0: "pattern-dots"]
        )
    }

    // MARK: - Положение по умолчанию

    func testDefaultPlacementCentersOrnament() throws {
        let outline = letterOutline(width: 60, height: 70)
        let ornament = squareOrnament(size: 100)

        let placement = defaultPlacement(for: outline, ornament: ornament)

        // Орнамент стоит в самом центре габаритов буквы: `center` — смещение
        // относительно центра буквы, поэтому оно нулевое.
        XCTAssertEqual(placement.center.x, 0, accuracy: 0.01)
        XCTAssertEqual(placement.center.y, 0, accuracy: 0.01)

        let absolute = Vec2(
            x: outline.bounds.center.x + placement.center.x,
            y: outline.bounds.center.y + placement.center.y
        )
        XCTAssertEqual(absolute.x, outline.bounds.center.x, accuracy: 0.01)
        XCTAssertEqual(absolute.y, outline.bounds.center.y, accuracy: 0.01)

        // Размер — 35% высоты буквы.
        XCTAssertEqual(
            placement.sizeMM,
            OrnamentPlacementLimits.defaultSizeRatio * outline.bounds.height,
            accuracy: 0.01
        )
    }

    func testDefaultPlacementFitsNarrowLetter() throws {
        // Узкая буква «I» из системного Arial Bold.
        let font = FontRef(postScriptName: "Arial-BoldMT", fileURL: nil)
        let shaped = try shape(text: "I", font: font, capHeightMM: 70)
        let glyph = try XCTUnwrap(shaped.first?.glyph)
        let outline = try glyphOutline(glyph: glyph, font: font, capHeightMM: 70)

        let ornament = squareOrnament(size: 100)
        let placement = defaultPlacement(for: outline, ornament: ornament)

        // Орнамент не выходит за ширину буквы.
        XCTAssertLessThanOrEqual(placement.sizeMM, 0.9 * outline.bounds.width)
        // Узкая буква ограничивает размер сильнее, чем высота.
        XCTAssertLessThan(
            placement.sizeMM,
            OrnamentPlacementLimits.defaultSizeRatio * outline.bounds.height
        )
    }

    // MARK: - Перемещение, размер, удаление

    func testMoveAccumulates() {
        var project = project(placement: OrnamentPlacement(center: Vec2(x: 0, y: 0), sizeMM: 20))

        project.moveOrnament(letterIndex: 0, by: Vec2(x: 3, y: 0))
        project.moveOrnament(letterIndex: 0, by: Vec2(x: 3, y: 0))

        XCTAssertEqual(project.ornaments[0]?.center.x ?? 0, 6, accuracy: 0.0001)
        XCTAssertEqual(project.ornaments[0]?.center.y ?? 0, 0, accuracy: 0.0001)
    }

    func testResizeClampsToRange() {
        var project = project(placement: OrnamentPlacement(center: Vec2(x: 0, y: 0), sizeMM: 20))
        let height = 70.0

        project.resizeOrnament(letterIndex: 0, to: 1000, letterHeightMM: height)
        XCTAssertEqual(project.ornaments[0]?.sizeMM ?? 0, 2.0 * height, accuracy: 0.0001)

        project.resizeOrnament(letterIndex: 0, to: 0.1, letterHeightMM: height)
        XCTAssertEqual(project.ornaments[0]?.sizeMM ?? 0, 0.05 * height, accuracy: 0.0001)

        project.resizeOrnament(letterIndex: 0, to: 35, letterHeightMM: height)
        XCTAssertEqual(project.ornaments[0]?.sizeMM ?? 0, 35, accuracy: 0.0001)
    }

    func testRemoveOrnament() {
        var project = project(placement: OrnamentPlacement(center: Vec2(x: 0, y: 0), sizeMM: 20))

        project.removeOrnament(letterIndex: 0)

        XCTAssertNil(project.ornaments[0])
        XCTAssertNil(project.ornamentIDs[0])
    }

    func testSetOrnamentStoresPlacement() {
        var project = Project(text: "A", font: FontRef(postScriptName: "Arial-BoldMT"))
        let placement = OrnamentPlacement(center: Vec2(x: 1, y: -2), sizeMM: 30)

        project.setOrnament(letterIndex: 0, id: "pattern-stars", placement: placement)

        XCTAssertEqual(project.ornamentIDs[0], "pattern-stars")
        XCTAssertEqual(project.ornaments[0]?.center.x ?? 0, 1, accuracy: 0.0001)
        XCTAssertEqual(project.ornaments[0]?.sizeMM ?? 0, 30, accuracy: 0.0001)
    }
}
