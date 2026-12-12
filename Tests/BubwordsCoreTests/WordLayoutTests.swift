import XCTest
import Foundation
@testable import BubwordsCore

/// Тесты раскладки слова на столе.
final class WordLayoutTests: XCTestCase {

    /// Шрифт с кириллицей (Arial Bold).
    static let font = FontRef(postScriptName: "Arial-BoldMT", fileURL: nil)

    /// Модель проекта для проверки.
    func project(
        _ text: String,
        letterSpacingMM: Double = 0,
        fitToPlate: Bool = false,
        capHeightMM: Double = 70
    ) -> Project {
        Project(
            text: text,
            font: WordLayoutTests.font,
            shape: LetterShape(capHeightMM: capHeightMM),
            letterSpacingMM: letterSpacingMM,
            fitToPlate: fitToPlate
        )
    }

    // MARK: - Продвижение букв

    func testLettersAdvance() throws {
        let layout = try layoutWord(project("АБ"))

        XCTAssertEqual(layout.letters.count, 2, "В слове «АБ» должно быть две буквы")

        let first = layout.letters[0]
        let second = layout.letters[1]

        XCTAssertGreaterThan(
            second.origin.x,
            first.origin.x + first.bounds.width * 0.5,
            "Вторая буква должна начинаться правее середины первой"
        )
        XCTAssertGreaterThanOrEqual(
            second.bounds.min.x,
            first.bounds.max.x,
            "Буквы не должны пересекаться по X"
        )

        print(String(
            format: "ЗАМЕР РАСКЛАДКИ «АБ»: буква 1 x %.2f..%.2f, буква 2 x %.2f..%.2f, ширина слова %.2f мм",
            first.bounds.min.x, first.bounds.max.x,
            second.bounds.min.x, second.bounds.max.x,
            layout.bounds.width
        ))
    }

    // MARK: - Кернинг

    func testKerningIsNotLost() throws {
        let pair = try layoutWord(project("AV"))
        let singleA = try layoutWord(project("A"))
        let singleV = try layoutWord(project("V"))

        let sum = singleA.bounds.width + singleV.bounds.width
        XCTAssertLessThanOrEqual(
            pair.bounds.width,
            sum,
            "Ширина «AV» не должна превышать сумму ширин «A» и «V»: кернинг должен сохраняться"
        )

        print(String(
            format: "ЗАМЕР КЕРНИНГА: «AV» %.2f мм, «A» %.2f мм, «V» %.2f мм, сумма %.2f мм",
            pair.bounds.width, singleA.bounds.width, singleV.bounds.width, sum
        ))
    }

    // MARK: - Межбуквенный интервал

    func testLetterSpacing() throws {
        let tight = try layoutWord(project("АБ"))
        let loose = try layoutWord(project("АБ", letterSpacingMM: 5))

        let tightDistance = tight.letters[1].origin.x - tight.letters[0].origin.x
        let looseDistance = loose.letters[1].origin.x - loose.letters[0].origin.x

        XCTAssertEqual(looseDistance - tightDistance, 5, accuracy: 0.0001, "Интервал должен вырасти ровно на 5 мм")

        print(String(
            format: "ЗАМЕР ИНТЕРВАЛА: без интервала %.2f мм, с интервалом 5 мм — %.2f мм",
            tightDistance, looseDistance
        ))
    }

    // MARK: - Центрирование

    func testWordIsCenteredOnPlate() throws {
        let layout = try layoutWord(project("ТЕСТ"))

        XCTAssertEqual(layout.bounds.min.x, -layout.bounds.max.x, accuracy: 0.01, "Слово должно быть симметрично по X")
        XCTAssertEqual(layout.bounds.min.y, -layout.bounds.max.y, accuracy: 0.01, "Слово должно быть симметрично по Y")
        XCTAssertEqual(layout.bounds.center.x, 0, accuracy: 0.01)
        XCTAssertEqual(layout.bounds.center.y, 0, accuracy: 0.01)

        print(String(
            format: "ЗАМЕР ЦЕНТРИРОВАНИЯ «ТЕСТ»: x %.2f..%.2f, y %.2f..%.2f, ширина %.2f мм",
            layout.bounds.min.x, layout.bounds.max.x,
            layout.bounds.min.y, layout.bounds.max.y,
            layout.bounds.width
        ))
    }

    // MARK: - Вписывание в стол

    func testFitToPlateScalesDown() throws {
        let wide = try layoutWord(project("ТЕСТ"))
        XCTAssertGreaterThan(wide.bounds.width, 236, "Слово «ТЕСТ» должно быть шире рабочей области стола")

        let fitted = try layoutWord(project("ТЕСТ", fitToPlate: true))
        XCTAssertLessThanOrEqual(fitted.bounds.width, 236, "Слово должно вписаться в стол с полями по 10 мм")
        XCTAssertLessThan(fitted.scale, 1, "Слово должно быть уменьшено")
        XCTAssertEqual(fitted.scale, 236 / wide.bounds.width, accuracy: 0.0001, "Масштаб считается по ширине слова")

        let notFitted = try layoutWord(project("ТЕСТ", fitToPlate: false))
        XCTAssertEqual(notFitted.scale, 1, accuracy: 0.0001, "Без вписывания масштаб равен единице")
        XCTAssertEqual(notFitted.bounds.width, wide.bounds.width, accuracy: 0.0001)

        print(String(
            format: "ЗАМЕР ВПИСЫВАНИЯ: ширина «ТЕСТ» %.2f мм, после вписывания %.2f мм, масштаб %.4f",
            wide.bounds.width, fitted.bounds.width, fitted.scale
        ))
    }

    // MARK: - Пробелы

    func testSpacesProduceNoLetter() throws {
        let layout = try layoutWord(project("А Б"))

        XCTAssertEqual(layout.letters.count, 2, "Пробел не должен давать букву")
        XCTAssertEqual(layout.letters[0].index, 0, "Индекс первой буквы — 0")
        XCTAssertEqual(layout.letters[1].index, 2, "Индекс второй буквы — 2 (пробел занимает индекс 1)")
        XCTAssertEqual(layout.letters[1].character, "Б")
    }

    // MARK: - Пустой текст

    func testEmptyTextThrows() throws {
        XCTAssertThrowsError(try layoutWord(project(""))) { error in
            XCTAssertEqual(error as? LayoutError, LayoutError.emptyText)
        }
        XCTAssertThrowsError(try layoutWord(project("   "))) { error in
            XCTAssertEqual(error as? LayoutError, LayoutError.emptyText)
        }
    }

    // MARK: - Модель проекта

    func testProjectIsCodable() throws {
        let model = Project(
            text: "СЛОВО",
            font: WordLayoutTests.font,
            shape: LetterShape(capHeightMM: 70, thicknessMM: 22, roundnessMM: 8),
            letterSpacingMM: 5,
            relief: ReliefSpec(mode: .deboss, depthMM: 3),
            ornaments: [0: OrnamentPlacement(center: Vec2(x: 1, y: 2), sizeMM: 20)],
            ornamentIDs: [0: "apple"],
            fitToPlate: true
        )

        let data = try JSONEncoder().encode(model)
        let restored = try JSONDecoder().decode(Project.self, from: data)

        XCTAssertEqual(restored, model, "Модель проекта должна переживать кодирование без потерь")
    }
}
