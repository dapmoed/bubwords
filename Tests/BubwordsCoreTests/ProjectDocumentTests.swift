import XCTest
@testable import BubwordsCore

/// Тесты документа проекта: JSON-сериализация и снимки для отмены изменений.
final class ProjectDocumentTests: XCTestCase {

    func testProjectRoundTrip() throws {
        let project = makeProject()
        let document = ProjectDocument(project: project)

        let data = try document.encoded()
        let restored = try ProjectDocument(decoding: data)

        XCTAssertEqual(restored.project, project)
        XCTAssertEqual(restored.project.ornamentIDs.count, 3)
        XCTAssertEqual(restored.project.ornaments.count, 3)
        XCTAssertEqual(restored.project.relief, project.relief)
        XCTAssertEqual(restored.project.shape, project.shape)
    }

    func testUndoSnapshotRestoresState() throws {
        let original = makeProject()
        var project = original

        let before = ProjectSnapshot(project)
        project.shape.capHeightMM = 95
        project.text = "ДРУГОЕ"
        let after = ProjectSnapshot(project)

        XCTAssertNotEqual(before, after, "снимки до и после изменения должны различаться")

        // Восстановление снимка возвращает исходное состояние.
        project = before.project
        XCTAssertEqual(project, original)
        XCTAssertEqual(project.shape.capHeightMM, original.shape.capHeightMM)
        XCTAssertEqual(project.text, original.text)
    }

    func testInvalidJSONThrows() {
        let garbage = Data("{ это не JSON".utf8)
        XCTAssertThrowsError(try ProjectDocument(decoding: garbage))
        XCTAssertThrowsError(try ProjectDocument(decoding: Data()))
    }

    func testDocumentWithoutProjectFailsToDecode() {
        // JSON без поля «project» не является документом проекта.
        let data = Data(#"{"version": 1}"#.utf8)
        XCTAssertThrowsError(try ProjectDocument(decoding: data))
    }

    // MARK: - Фистуры

    private func makeProject() -> Project {
        Project(
            text: "СЛОВО",
            font: FontRef(postScriptName: "Arial-BoldMT"),
            shape: LetterShape(capHeightMM: 70, thicknessMM: 22, roundnessMM: 8),
            letterSpacingMM: 2,
            relief: ReliefSpec(mode: .emboss, depthMM: 2.5, softnessMM: 1, edgeMarginMM: 3),
            ornaments: [
                0: OrnamentPlacement(center: Vec2(x: 0, y: 1), sizeMM: 18, rotationDegrees: 15, mirrored: true),
                2: OrnamentPlacement(center: Vec2(x: -2, y: 0), sizeMM: 20),
                4: OrnamentPlacement(center: Vec2(x: 1, y: -1), sizeMM: 16)
            ],
            ornamentIDs: [
                0: "apple",
                2: "heart",
                4: "pattern-stars"
            ],
            fitToPlate: true
        )
    }
}
