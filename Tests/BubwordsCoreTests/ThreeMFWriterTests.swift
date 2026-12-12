import XCTest
@testable import BubwordsCore

/// Куб 10×10×10 мм: 8 вершин, 12 треугольников, обмотка наружу.
enum ThreeMFCube {
    static func cube(edge: Double = 10) -> TriangleMesh {
        let vertices: [Vec3] = [
            Vec3(x: 0, y: 0, z: 0),
            Vec3(x: edge, y: 0, z: 0),
            Vec3(x: edge, y: edge, z: 0),
            Vec3(x: 0, y: edge, z: 0),
            Vec3(x: 0, y: 0, z: edge),
            Vec3(x: edge, y: 0, z: edge),
            Vec3(x: edge, y: edge, z: edge),
            Vec3(x: 0, y: edge, z: edge)
        ]

        let triangles: [[UInt32]] = [
            [0, 3, 2], [0, 2, 1],          // низ
            [4, 5, 6], [4, 6, 7],          // верх
            [0, 1, 5], [0, 5, 4],          // перед (y = 0)
            [1, 2, 6], [1, 6, 5],          // право (x = edge)
            [2, 3, 7], [2, 7, 6],          // зад (y = edge)
            [3, 0, 4], [3, 4, 7]           // лево (x = 0)
        ]

        return TriangleMesh(vertices: vertices, indices: triangles.flatMap { $0 })
    }
}

/// Тесты экспорта 3MF: собственная ZIP-обёртка (без сжатия) и разбор модели.
final class ThreeMFWriterTests: XCTestCase {

    private var workDir: URL!

    override func setUpWithError() throws {
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bubwords-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workDir {
            try? FileManager.default.removeItem(at: workDir)
        }
    }

    // MARK: - Проверки архива

    func testArchiveLayout() throws {
        let url = workDir.appendingPathComponent("layout.3mf")
        try writeThreeMF(ThreeMFCube.cube(), to: url, objectName: "Куб")

        let data = try Data(contentsOf: url)
        XCTAssertEqual(Array(data.prefix(4)), [0x50, 0x4B, 0x03, 0x04], "Файл начинается с сигнатуры ZIP")

        let archive = try ZipArchive(contentsOf: url)
        let names = archive.entries.map(\.name)
        XCTAssertTrue(names.contains("[Content_Types].xml"))
        XCTAssertTrue(names.contains("_rels/.rels"))
        XCTAssertTrue(names.contains("3D/3dmodel.model"))
    }

    func testArchiveEntriesHaveValidCRC() throws {
        let url = workDir.appendingPathComponent("crc.3mf")
        try writeThreeMF(ThreeMFCube.cube(), to: url, objectName: "Куб")

        let archive = try ZipArchive(contentsOf: url)
        for entry in archive.entries {
            let payload = try XCTUnwrap(archive.data(for: entry.name), "Нет данных для \(entry.name)")
            XCTAssertEqual(Crc32.checksum(payload), entry.crc32, "CRC32 для \(entry.name)")
        }
    }

    // MARK: - Проверки модели

    func testModelUnitsAreMillimeters() throws {
        let url = workDir.appendingPathComponent("units.3mf")
        try writeThreeMF(ThreeMFCube.cube(), to: url, objectName: "Куб")

        let archive = try ZipArchive(contentsOf: url)
        let modelXML = try XCTUnwrap(archive.data(for: "3D/3dmodel.model"))
        let text = String(decoding: modelXML, as: UTF8.self)

        XCTAssertTrue(text.contains("unit=\"millimeter\""), "Единицы модели — миллиметры")
    }

    func testRoundTrip() throws {
        let url = workDir.appendingPathComponent("roundtrip.3mf")
        let original = ThreeMFCube.cube()
        try writeThreeMF(original, to: url, objectName: "Куб")

        let restored = try readThreeMF(url)

        XCTAssertEqual(restored.indices.count / 3, 12, "Количество треугольников сохранилось")
        XCTAssertEqual(restored.vertices.count, original.vertices.count)
        XCTAssertEqual(
            solidStats(restored).volumeMM3,
            solidStats(original).volumeMM3,
            accuracy: 0.001,
            "Объём сохранился"
        )
        XCTAssertEqual(solidStats(restored).bounds.min, solidStats(original).bounds.min)
        XCTAssertEqual(solidStats(restored).bounds.max, solidStats(original).bounds.max)
    }

    func testObjectNameIsStored() throws {
        let url = workDir.appendingPathComponent("name.3mf")
        try writeThreeMF(ThreeMFCube.cube(), to: url, objectName: "Буква A")

        let archive = try ZipArchive(contentsOf: url)
        let modelXML = try XCTUnwrap(archive.data(for: "3D/3dmodel.model"))
        let text = String(decoding: modelXML, as: UTF8.self)

        XCTAssertTrue(text.contains("Буква A"), "Имя объекта сохранено в XML")
    }

    func testVerticesAreFinite() throws {
        // Объёмная «буква»: две ступени по Z — проверяем, что в файле нет NaN и бесконечностей.
        let mesh = ThreeMFCube.cube()
        let url = workDir.appendingPathComponent("finite.3mf")
        try writeThreeMF(mesh, to: url, objectName: "СЛОВО")

        let archive = try ZipArchive(contentsOf: url)
        let modelXML = try XCTUnwrap(archive.data(for: "3D/3dmodel.model"))
        let text = String(decoding: modelXML, as: UTF8.self)

        XCTAssertFalse(text.contains("nan"), "Нет NaN в модели")
        XCTAssertFalse(text.contains("inf"), "Нет бесконечностей в модели")

        let restored = try readThreeMF(url)
        for vertex in restored.vertices {
            XCTAssertTrue(vertex.x.isFinite && vertex.y.isFinite && vertex.z.isFinite)
        }
    }

    func testSeveralObjectsKeepSeparateVertexNumbering() throws {
        let url = workDir.appendingPathComponent("two.3mf")
        try writeThreeMF(
            [ThreeMFCube.cube(), ThreeMFCube.cube(edge: 20)],
            objectNames: ["Первый", "Второй"],
            to: url
        )

        let restored = try readThreeMF(url)
        XCTAssertEqual(restored.vertices.count, 16, "Вершины обоих объектов")
        XCTAssertEqual(restored.indices.count / 3, 24, "Треугольники обоих объектов")
        XCTAssertEqual(solidStats(restored).volumeMM3, 1000 + 8000, accuracy: 0.01)
    }

    func testReadingBrokenFileThrows() throws {
        let url = workDir.appendingPathComponent("broken.3mf")
        try Data("не zip".utf8).write(to: url)

        XCTAssertThrowsError(try readThreeMF(url))
    }
}
