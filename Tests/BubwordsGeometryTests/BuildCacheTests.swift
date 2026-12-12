import XCTest
import Foundation
import BubwordsCore
@testable import BubwordsGeometry

/// Тесты кэша сборки по буквам, уровней качества и отмены сборки.
final class BuildCacheTests: XCTestCase {

    /// Шрифт с кириллицей (Arial Bold).
    static let font = FontRef(postScriptName: "Arial-BoldMT", fileURL: nil)

    /// Счётчик сборок.
    ///
    /// Замыкание сборки — `@Sendable`, поэтому обычную переменную оно менять
    /// не может: счётчик сделан объектом с замком.
    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        func increment() {
            lock.lock()
            value += 1
            lock.unlock()
        }

        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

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

    /// Орнаменты по идентификатору: «disc» — круг, «dot» — маленький круг.
    func resolver(_ id: String) throws -> OrnamentShape {
        switch id {
        case "disc":
            return disc(radius: 12)
        case "dot":
            return disc(radius: 4)
        default:
            throw GeometryError.invalidParameters("Неизвестный орнамент «\(id)»")
        }
    }

    /// Модель проекта для проверки.
    func project(
        _ text: String,
        ornamentIDs: [Int: String] = [:],
        ornaments: [Int: OrnamentPlacement] = [:]
    ) -> Project {
        Project(
            text: text,
            font: BuildCacheTests.font,
            shape: LetterShape(capHeightMM: 70),
            letterSpacingMM: 1,
            relief: ReliefSpec(mode: .emboss, depthMM: 2.0, softnessMM: 0.5, edgeMarginMM: 0),
            ornaments: ornaments,
            ornamentIDs: ornamentIDs,
            fitToPlate: false
        )
    }

    // MARK: - Кэш

    func testCacheHitReturnsSameMesh() async throws {
        let cache = BuildCache()
        let counter = Counter()
        let mesh = TriangleMesh(
            vertices: [
                Vec3(x: 0, y: 0, z: 0),
                Vec3(x: 10, y: 0, z: 0),
                Vec3(x: 0, y: 10, z: 0)
            ],
            indices: [0, 1, 2]
        )

        let first = try await cache.body(key: "буква") {
            counter.increment()
            return mesh
        }
        let second = try await cache.body(key: "буква") {
            counter.increment()
            return mesh
        }

        XCTAssertEqual(counter.count, 1, "Повторный запрос с тем же ключом не должен собирать тело заново")
        XCTAssertEqual(solidStats(first).triangleCount, solidStats(second).triangleCount)
        XCTAssertEqual(
            solidStats(first).volumeMM3,
            solidStats(second).volumeMM3,
            accuracy: 1e-9,
            "Тело из кэша должно совпадать с только что собранным"
        )
    }

    func testDifferentKeysBuildSeparately() async throws {
        let cache = BuildCache()
        let counter = Counter()
        let mesh = TriangleMesh(
            vertices: [
                Vec3(x: 0, y: 0, z: 0),
                Vec3(x: 10, y: 0, z: 0),
                Vec3(x: 0, y: 10, z: 0)
            ],
            indices: [0, 1, 2]
        )

        _ = try await cache.body(key: "первая") {
            counter.increment()
            return mesh
        }
        _ = try await cache.body(key: "вторая") {
            counter.increment()
            return mesh
        }

        XCTAssertEqual(counter.count, 2, "Разные ключи — разные сборки")
    }

    func testChangingOneLetterRebuildsOnlyIt() async throws {
        let cache = BuildCache()
        var model = project(
            "СЛОВО",
            ornamentIDs: [0: "dot", 1: "dot", 2: "dot", 3: "dot", 4: "dot"]
        )

        let coldStart = Date()
        _ = try buildWord(model, ornamentResolver: resolver, quality: .preview, cache: cache)
        let coldTime = Date().timeIntervalSince(coldStart)
        let first = await cache.statistics()
        XCTAssertEqual(first.builds, 5, "Каждая буква слова собирается отдельно")

        // Меняем положение орнамента на одной букве («Л», индекс 2). Положение
        // совпадает с положением по умолчанию, поэтому тело остаётся корректным,
        // а ключ кэша — другим.
        let outline = try LetterTestSupport.outline(
            of: "Л",
            font: LetterTestSupport.cyrillicBold,
            capHeightMM: 70
        )
        model.ornaments[2] = defaultOrnamentPlacement(outline: outline)

        let warmStart = Date()
        _ = try buildWord(model, ornamentResolver: resolver, quality: .preview, cache: cache)
        let warmTime = Date().timeIntervalSince(warmStart)
        let second = await cache.statistics()

        XCTAssertEqual(
            second.builds - first.builds,
            1,
            "Изменилась одна буква — пересобрана должна быть только она"
        )

        // Повторная сборка без изменений: все буквы из кэша.
        let cachedStart = Date()
        _ = try buildWord(model, ornamentResolver: resolver, quality: .preview, cache: cache)
        let cachedTime = Date().timeIntervalSince(cachedStart)
        let third = await cache.statistics()

        XCTAssertEqual(
            third.builds,
            second.builds,
            "Слово без изменений собирается целиком из кэша"
        )

        print(String(
            format: "ЗАМЕР ПЕРЕСБОРКИ «СЛОВО»: холодная %.2f с, изменение одной буквы %.2f с, без изменений %.2f с",
            coldTime, warmTime, cachedTime
        ))
    }

    // MARK: - Уровни качества

    func testPreviewIsLighterThanExport() throws {
        let model = project("ОК")

        let previewStart = Date()
        let preview = try buildWord(model, ornamentResolver: resolver, quality: .preview)
        let previewTime = Date().timeIntervalSince(previewStart)

        let exportStart = Date()
        let exported = try buildWord(model, ornamentResolver: resolver, quality: .export)
        let exportTime = Date().timeIntervalSince(exportStart)

        XCTAssertTrue(preview.stats.isClosed, "Тело превью должно быть замкнутым")
        XCTAssertTrue(exported.stats.isClosed, "Тело экспорта должно быть замкнутым")
        XCTAssertLessThan(
            preview.stats.triangleCount,
            exported.stats.triangleCount,
            "У превью должно быть меньше треугольников, чем у экспорта"
        )
        XCTAssertLessThan(
            previewTime,
            exportTime,
            "Превью должно собираться быстрее экспорта"
        )

        print(String(
            format: "ЗАМЕР КАЧЕСТВА «ОК»: превью %d треугольников за %.2f с, экспорт %d треугольников за %.2f с",
            preview.stats.triangleCount, previewTime,
            exported.stats.triangleCount, exportTime
        ))
    }

    func testExportUsesExportQuality() throws {
        let model = project("ОК")

        let exported = try exportMesh(model, ornamentResolver: resolver)
        let reference = try buildWord(model, ornamentResolver: resolver, quality: .export)

        XCTAssertEqual(
            solidStats(exported).triangleCount,
            reference.stats.triangleCount,
            "Экспорт должен давать то же тело, что и сборка с качеством export"
        )
        XCTAssertEqual(
            solidStats(exported).volumeMM3,
            reference.stats.volumeMM3,
            accuracy: abs(reference.stats.volumeMM3) * 0.001
        )
        XCTAssertTrue(solidStats(exported).isClosed, "Экспортируемое тело должно быть замкнутым")
    }

    // MARK: - Отмена сборки

    func testCancellationStopsBuild() async throws {
        let scheduler = BuildScheduler<String>(debounce: .milliseconds(20))

        let first = scheduler.schedule {
            try? await Task.sleep(for: .milliseconds(500))
            return "первая сборка"
        }
        let second = scheduler.schedule {
            "вторая сборка"
        }

        let firstResult = await first.value
        let secondResult = await second.value

        XCTAssertNil(firstResult, "Отменённая сборка не должна публиковать результат")
        XCTAssertEqual(secondResult, "вторая сборка", "Последняя сборка должна быть опубликована")
    }
}
