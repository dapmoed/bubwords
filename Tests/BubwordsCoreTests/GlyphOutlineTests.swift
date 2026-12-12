import XCTest
import CoreText
import Foundation
import BubwordsCore

/// Общие помощники для тестов контуров.
enum GlyphTestSupport {
    /// Шрифт по умолчанию — системный Arial Rounded Bold.
    static let roundedBold = FontRef(postScriptName: "ArialRoundedMTBold", fileURL: nil)

    /// Arial Rounded Bold не содержит кириллицы, поэтому для кириллических
    /// символов берётся системный Arial Bold.
    static let cyrillicBold = FontRef(postScriptName: "Arial-BoldMT", fileURL: nil)

    /// Ориентированная площадь контура (формула Гаусса), мм².
    static func signedArea(_ points: [Vec2]) -> Double {
        guard points.count >= 3 else { return 0 }
        var sum = 0.0
        for index in points.indices {
            let current = points[index]
            let next = points[(index + 1) % points.count]
            sum += current.x * next.y - next.x * current.y
        }
        return sum / 2
    }

    /// Чистая площадь фигуры (внешний контур минус дырки), мм².
    static func netArea(_ contours: [[Vec2]]) -> Double {
        contours.reduce(0) { $0 + signedArea($1) }
    }

    /// Контур символа (по умолчанию 70 мм по высоте заглавных).
    static func outline(
        of character: Character,
        font: FontRef = roundedBold,
        capHeightMM: Double = 70,
        chordToleranceMM: Double = 0.02
    ) throws -> GlyphOutline {
        let shaped = try shape(text: String(character), font: font, capHeightMM: capHeightMM)
        let glyph = try XCTUnwrap(shaped.first?.glyph, "Символ \(character) не раскладывается")
        return try glyphOutline(
            glyph: glyph,
            font: font,
            capHeightMM: capHeightMM,
            chordToleranceMM: chordToleranceMM
        )
    }
}

final class GlyphOutlineTests: XCTestCase {

    func testLetterBHasThreeContours() throws {
        let outline = try GlyphTestSupport.outline(of: "B")
        XCTAssertEqual(outline.contours.count, 3, "У «B» внешний контур и две дырки")
        for contour in outline.contours {
            XCTAssertGreaterThanOrEqual(contour.count, 4, "В каждом контуре не меньше четырёх точек")
            XCTAssertNotEqual(contour.first, contour.last, "Замыкающая точка не дублируется")
        }
    }

    func testOutlineHeightMatchesCapHeight() throws {
        // Arial Rounded Bold: метрика высоты заглавных учитывает скруглённый
        // вынос над плоскими буквами, поэтому высоту проверяем на Arial Bold,
        // где верх «B» совпадает с высотой заглавных.
        let outline = try GlyphTestSupport.outline(of: "B", font: GlyphTestSupport.cyrillicBold)
        XCTAssertEqual(outline.bounds.height, 70, accuracy: 0.5)
        XCTAssertEqual(outline.bounds.min.y, 0, accuracy: 0.5)
    }

    func testChordToleranceLimitsPointCount() throws {
        let coarse = try GlyphTestSupport.outline(of: "O", chordToleranceMM: 0.02)
        let fine = try GlyphTestSupport.outline(of: "O", chordToleranceMM: 0.001)

        let coarseCount = try XCTUnwrap(coarse.contours.first?.count)
        let fineCount = try XCTUnwrap(fine.contours.first?.count)
        XCTAssertLessThanOrEqual(coarseCount, 400, "При допуске 0,02 мм точек должно быть не больше 400")
        XCTAssertLessThan(coarseCount, fineCount, "Мелкий допуск даёт больше точек")
    }

    func testChordToleranceKeepsAreaClose() throws {
        let coarse = try GlyphTestSupport.outline(of: "O", chordToleranceMM: 0.02)
        let fine = try GlyphTestSupport.outline(of: "O", chordToleranceMM: 0.001)

        let coarseArea = abs(GlyphTestSupport.netArea(coarse.contours))
        let fineArea = abs(GlyphTestSupport.netArea(fine.contours))
        XCTAssertGreaterThan(fineArea, 0)
        XCTAssertEqual(coarseArea, fineArea, accuracy: fineArea * 0.005, "Расхождение площадей больше 0,5%")
    }

    func testCyrillicHolesAndPunctuation() throws {
        for character: Character in ["Б", "Ю", "Ы"] {
            let outline = try GlyphTestSupport.outline(of: character, font: GlyphTestSupport.cyrillicBold)
            XCTAssertFalse(outline.contours.isEmpty, "Символ \(character) должен иметь контуры")
            for contour in outline.contours {
                XCTAssertGreaterThanOrEqual(contour.count, 4)
            }
        }

        for character: Character in ["8", "!"] {
            let outline = try GlyphTestSupport.outline(of: character)
            XCTAssertFalse(outline.contours.isEmpty, "Символ \(character) должен иметь контуры")
            for contour in outline.contours {
                XCTAssertGreaterThanOrEqual(contour.count, 4)
            }
        }

        let space = try GlyphTestSupport.outline(of: " ")
        XCTAssertTrue(space.contours.isEmpty, "У пробела контуров нет")
    }

    func testUnknownFontThrows() throws {
        let unknown = FontRef(postScriptName: "NoSuchFont", fileURL: nil)
        XCTAssertThrowsError(try shape(text: "A", font: unknown, capHeightMM: 70)) { error in
            XCTAssertEqual(error as? FontError, .fontNotFound("NoSuchFont"))
        }
    }

    func testRegisteredFontFileMatchesSystemFont() throws {
        let source = URL(fileURLWithPath: "/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: source.path), "Системный Arial Rounded Bold недоступен")

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("bubwords-font-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let copy = directory.appendingPathComponent("Arial Rounded Bold.ttf")
        try FileManager.default.copyItem(at: source, to: copy)

        let registered = try registerFont(at: copy)
        XCTAssertEqual(registered.postScriptName, "ArialRoundedMTBold")

        let registeredOutline = try GlyphTestSupport.outline(of: "B", font: registered)
        let systemOutline = try GlyphTestSupport.outline(of: "B")

        let registeredArea = abs(GlyphTestSupport.netArea(registeredOutline.contours))
        let systemArea = abs(GlyphTestSupport.netArea(systemOutline.contours))
        XCTAssertGreaterThan(systemArea, 0)
        XCTAssertEqual(registeredArea, systemArea, accuracy: systemArea * 0.0001, "Расхождение с системным шрифтом больше 0,01%")
    }
}
