import XCTest
import Foundation
import CoreGraphics
import ImageIO
import BubwordsCore

/// Тесты встроенной библиотеки орнаментов (Задача 10).
final class OrnamentLibraryTests: XCTestCase {

    // MARK: - Индекс загружается

    func testIndexLoads() {
        let library = OrnamentLibrary()
        let items = library.items(in: nil)

        XCTAssertGreaterThanOrEqual(
            items.count,
            60,
            "В библиотеке должно быть не меньше 60 элементов, а получилось \(items.count)"
        )

        var identifiers = Set<String>()
        for item in items {
            XCTAssertFalse(item.name.isEmpty, "Элемент \(item.id) должен иметь имя")
            XCTAssertTrue(
                item.name.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF },
                "Имя элемента \(item.id) должно быть на русском: «\(item.name)»"
            )
            XCTAssertTrue(
                identifiers.insert(item.id).inserted,
                "Идентификатор \(item.id) должен быть уникальным"
            )
        }
    }

    // MARK: - Каждый элемент даёт форму

    func testEveryItemResolvesToShape() {
        let library = OrnamentLibrary()
        let items = library.items(in: nil)
        XCTAssertFalse(items.isEmpty)

        for item in items {
            let shape = try? library.shape(id: item.id)
            XCTAssertNotNil(shape, "Элемент \(item.id) должен давать форму")
            guard let shape else { continue }
            XCTAssertFalse(shape.contours.isEmpty, "Форма элемента \(item.id) должна иметь контуры")
            XCTAssertGreaterThan(shape.area, 0, "Площадь формы элемента \(item.id) должна быть положительной")
        }
    }

    // MARK: - Категории заполнены

    func testCategoriesArePopulated() {
        let library = OrnamentLibrary()

        for category in OrnamentCategory.allCases where category != .patterns {
            let items = library.items(in: category)
            XCTAssertGreaterThanOrEqual(
                items.count,
                5,
                "В категории \(category.rawValue) должно быть не меньше 5 элементов"
            )
        }

        let patterns = library.items(in: .patterns)
        XCTAssertEqual(patterns.count, PatternKind.allCases.count, "В категории узоров должны быть все шесть узоров")

        var kinds = Set<PatternKind>()
        for item in patterns {
            guard case .pattern(let kind) = item.kind else {
                XCTFail("Элемент узора \(item.id) должен иметь вид pattern, а не \(item.kind)")
                continue
            }
            kinds.insert(kind)
        }
        XCTAssertEqual(kinds, Set(PatternKind.allCases), "В категории узоров должны быть все виды PatternKind")
    }

    // MARK: - Лицензия на месте

    func testLicenseFileIsPresent() {
        guard let text = OrnamentLibrary.licenseText else {
            XCTFail("Файл LICENSE-twemoji.txt должен читаться из ресурсов пакета")
            return
        }
        XCTAssertTrue(
            text.contains("Creative Commons Attribution 4.0"),
            "Лицензия должна упоминать Creative Commons Attribution 4.0"
        )
        XCTAssertTrue(
            text.contains("Twemoji"),
            "Лицензия должна называть источник — Twemoji"
        )
    }

    // MARK: - Неизвестный идентификатор

    func testUnknownIDThrows() {
        let library = OrnamentLibrary()
        XCTAssertThrowsError(try library.shape(id: "несуществующий-орнамент")) { error in
            XCTAssertEqual(error as? OrnamentLibraryError, .unknownItem("несуществующий-орнамент"))
        }
    }

    // MARK: - Импорт пользовательского файла

    func testImportFileAddsItem() throws {
        let library = OrnamentLibrary()
        let countBefore = library.items(in: nil).count

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ornament-import-\(UUID().uuidString).svg")
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="36" height="36" viewBox="0 0 36 36">
          <path fill="#000000" d="M6 6 H30 V30 H6 Z"/>
        </svg>
        """
        try svg.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let item = try library.importFile(at: url)
        XCTAssertFalse(item.id.isEmpty)
        XCTAssertFalse(item.name.isEmpty)

        XCTAssertEqual(library.items(in: nil).count, countBefore + 1, "Импортированный элемент должен появиться в библиотеке")
        XCTAssertNotNil(library.item(id: item.id), "Импортированный элемент должен находиться по идентификатору")

        let shape = try library.shape(id: item.id)
        XCTAssertFalse(shape.contours.isEmpty, "Форма импортированного элемента должна иметь контуры")
        XCTAssertGreaterThan(shape.area, 0, "Площадь формы импортированного элемента должна быть положительной")
    }

    func testImportUnsupportedFileThrows() throws {
        let library = OrnamentLibrary()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ornament-import-\(UUID().uuidString).txt")
        try "не картинка".write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try library.importFile(at: url)) { error in
            guard case .unsupportedFileType = error as? OrnamentLibraryError else {
                XCTFail("Ожидалась ошибка unsupportedFileType, получено \(error)")
                return
            }
        }
    }

    func testImportPNGAddsItem() throws {
        let library = OrnamentLibrary()

        // Квадрат 64×64 пикселя с прозрачным фоном и залитым квадратом.
        let width = 64
        let height = 64
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 16..<48 {
            for x in 16..<48 {
                let offset = (y * width + x) * 4
                pixels[offset] = 0
                pixels[offset + 1] = 0
                pixels[offset + 2] = 0
                pixels[offset + 3] = 255
            }
        }

        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cgImage = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            XCTFail("Не удалось собрать тестовую картинку")
            return
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ornament-import-\(UUID().uuidString).png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        guard let destination else {
            XCTFail("Не удалось создать PNG-файл")
            return
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), "PNG-файл должен быть записан")
        defer { try? FileManager.default.removeItem(at: url) }

        let item = try library.importFile(at: url)
        let shape = try library.shape(id: item.id)
        XCTAssertFalse(shape.contours.isEmpty, "Форма импортированного PNG должна иметь контуры")
        XCTAssertGreaterThan(shape.area, 0, "Площадь формы импортированного PNG должна быть положительной")
    }
}
