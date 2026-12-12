import XCTest
import BubwordsCore

/// Куб 10×10×10 мм с общей вершинойной сеткой (8 вершин, 12 треугольников).
enum CubeMesh {
    static func cube(edge: Double = 10, open: Bool = false) -> TriangleMesh {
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

        // Обмотка согласована наружу (нормали граней смотрят от центра куба).
        var triangles: [[UInt32]] = [
            [0, 3, 2], [0, 2, 1],          // низ
            [4, 5, 6], [4, 6, 7],          // верх
            [0, 1, 5], [0, 5, 4],          // перед (y = 0)
            [1, 2, 6], [1, 6, 5],          // право (x = edge)
            [2, 3, 7], [2, 7, 6],          // зад (y = edge)
            [3, 0, 4], [3, 4, 7]           // лево (x = 0)
        ]
        if open {
            triangles.removeLast(2)       // убираем левую грань
        }

        return TriangleMesh(vertices: vertices, indices: triangles.flatMap { $0 })
    }
}

final class TriangleMeshTests: XCTestCase {

    func testCubeStats() {
        let stats = solidStats(CubeMesh.cube())

        XCTAssertEqual(stats.vertexCount, 8)
        XCTAssertEqual(stats.triangleCount, 12)
        XCTAssertEqual(stats.volumeMM3, 1000, accuracy: 0.001)
        XCTAssertTrue(stats.isClosed, "Куб замкнут")
        XCTAssertEqual(stats.bounds.min, Vec3(x: 0, y: 0, z: 0))
        XCTAssertEqual(stats.bounds.max, Vec3(x: 10, y: 10, z: 10))
    }

    func testOpenMeshIsNotClosed() {
        let stats = solidStats(CubeMesh.cube(open: true))

        XCTAssertEqual(stats.triangleCount, 10)
        XCTAssertFalse(stats.isClosed, "Куб без грани не замкнут")
    }
}
