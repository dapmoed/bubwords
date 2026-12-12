import XCTest
import Foundation
import BubwordsCore

/// Тесты записи и чтения бинарного STL.
final class STLWriterTests: XCTestCase {

    private var workDir: URL!

    override func setUpWithError() throws {
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bubwords-stl-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory = workDir {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// Куб 10×10×10 мм: 8 вершин, 12 треугольников.
    private func cube(side: Double = 10) -> TriangleMesh {
        let vertices = [
            Vec3(x: 0, y: 0, z: 0),
            Vec3(x: side, y: 0, z: 0),
            Vec3(x: side, y: side, z: 0),
            Vec3(x: 0, y: side, z: 0),
            Vec3(x: 0, y: 0, z: side),
            Vec3(x: side, y: 0, z: side),
            Vec3(x: side, y: side, z: side),
            Vec3(x: 0, y: side, z: side)
        ]
        let indices: [UInt32] = [
            0, 2, 1, 0, 3, 2, // низ
            4, 5, 6, 4, 6, 7, // верх
            0, 1, 5, 0, 5, 4, // перед
            1, 2, 6, 1, 6, 5, // правая
            2, 3, 7, 2, 7, 6, // зад
            3, 0, 4, 3, 4, 7 // левая
        ]
        return TriangleMesh(vertices: vertices, indices: indices)
    }

    func testRoundTrip() throws {
        let original = cube()
        let url = workDir.appendingPathComponent("cube.stl")
        try writeSTL(original, to: url)

        let restored = try readSTL(url)

        XCTAssertEqual(restored.indices.count / 3, original.indices.count / 3, "Число треугольников не изменилось")

        let originalVolume = abs(solidStats(original).volumeMM3)
        let restoredVolume = abs(solidStats(restored).volumeMM3)
        XCTAssertEqual(restoredVolume, originalVolume, accuracy: originalVolume * 0.0001, "Объём отличается больше чем на 0,01%")
    }

    func testBinaryHeader() throws {
        let mesh = cube()
        let url = workDir.appendingPathComponent("cube.stl")
        try writeSTL(mesh, to: url)

        let data = try Data(contentsOf: url)
        let triangleCount = mesh.indices.count / 3

        XCTAssertEqual(data.count, 84 + 50 * triangleCount, "Размер бинарного STL: 84 + 50 × N")

        // Первые 80 байт — заголовок, дальше счётчик треугольников.
        let header = data.prefix(80)
        XCTAssertNotEqual(Array(header), [UInt8](repeating: 0, count: 80), "Заголовок не должен быть пустым")

        let counterBytes = data[80..<84]
        let counter = counterBytes.withUnsafeBytes { raw -> UInt32 in
            UInt32(littleEndian: raw.loadUnaligned(as: UInt32.self))
        }
        XCTAssertEqual(Int(counter), triangleCount, "Счётчик треугольников в заголовке")
    }

    func testBrokenFileThrows() throws {
        let url = workDir.appendingPathComponent("broken.stl")
        try Data(repeating: 0, count: 40).write(to: url)

        XCTAssertThrowsError(try readSTL(url)) { error in
            XCTAssertEqual(error as? STLError, .fileTooShort)
        }
    }
}
