import XCTest
import Foundation
@testable import BubwordsCore

/// Встроенный шрифт и параметры тела буквы.
final class BundledFontTests: XCTestCase {

    func testBundledFontIsRegisteredAndCoversCyrillic() throws {
        BundledFonts.registerAll()

        let font = CTFontCreateWithName(BundledFonts.comfortaaBold as CFString, 60, nil)
        let postScript = CTFontCopyPostScriptName(font) as String
        XCTAssertEqual(postScript, BundledFonts.comfortaaBold, "Шрифт должен найтись по имени")

        // Кириллица: без неё буква не напечатается.
        for character in Array("БЖЭЮЯбжэюя") {
            var utf16 = Array(String(character).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
            let found = CTFontGetGlyphsForCharacters(font, &utf16, &glyphs, utf16.count)
            XCTAssertTrue(found, "Символ \(character) должен иметь глиф")
            XCTAssertNotEqual(glyphs[0], 0, "Символ \(character) должен иметь глиф")
        }
    }

    func testOldProjectWithoutExpansionStillDecodes() throws {
        // Старый проект: поля «толщина штриха» в нём нет.
        let json = """
        {
          "capHeightMM": 70,
          "thicknessMM": 22,
          "roundnessMM": 8,
          "bottomChamferMM": 0
        }
        """
        let shape = try JSONDecoder().decode(LetterShape.self, from: Data(json.utf8))
        XCTAssertEqual(shape.strokeExpansionMM, 0, "Отсутствующее поле читается как ноль")
        XCTAssertEqual(shape.capHeightMM, 70)
    }
}
