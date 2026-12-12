import XCTest
@testable import BubwordsCore

/// Тесты нормалей с порогом излома: вершины делятся на группы граней,
/// поэтому у куба появляются новые вершины на рёбрах, а у гладкой сферы
/// вершины остаются общими.
final class MeshNormalsTests: XCTestCase {

    func testCubeNormalsAreAxisAligned() throws {
        let cube = makeCube()
        let result = vertexNormals(cube)

        // У куба 8 исходных вершин, но каждая вершина принадлежит трём
        // граням с разными нормалями — значит, вершина разбивается на три.
        XCTAssertGreaterThan(result.positions.count, 8)
        XCTAssertEqual(result.positions.count, result.normals.count)
        XCTAssertEqual(result.indices.count, cube.indices.count)

        for normal in result.normals {
            let length = sqrt(normal.x * normal.x + normal.y * normal.y + normal.z * normal.z)
            XCTAssertEqual(length, 1, accuracy: 1e-9, "нормаль должна быть единичной")

            // Нормаль параллельна одной из осей.
            let components = [normal.x, normal.y, normal.z].map { abs($0) }
            XCTAssertEqual(components.filter { $0 > 1e-9 }.count, 1)
            for component in components {
                XCTAssertTrue(component < 1e-9 || abs(component - 1) < 1e-9)
            }
        }
    }

    func testSmoothSphereHasSharedNormals() throws {
        let sphere = makeSphere(segments: 32, rings: 16)
        let result = vertexNormals(sphere)

        // Гладкая сфера: все грани, сходящиеся в вершине, образуют одну
        // группу, поэтому число вершин не растёт.
        XCTAssertGreaterThanOrEqual(result.positions.count, sphere.vertices.count)
        XCTAssertLessThanOrEqual(
            result.positions.count,
            Int(Double(sphere.vertices.count) * 1.05),
            "гладкие грани не должны разбивать вершины"
        )
        XCTAssertEqual(result.indices.count, sphere.indices.count)

        for normal in result.normals {
            let length = sqrt(normal.x * normal.x + normal.y * normal.y + normal.z * normal.z)
            XCTAssertEqual(length, 1, accuracy: 1e-9, "нормаль должна быть единичной")
        }
    }

    func testEmptyMeshProducesEmptyResult() {
        let result = vertexNormals(TriangleMesh(vertices: [], indices: []))
        XCTAssertTrue(result.positions.isEmpty)
        XCTAssertTrue(result.normals.isEmpty)
        XCTAssertTrue(result.indices.isEmpty)
    }

    // MARK: - Фистуры

    /// Куб 20×20×20 мм с центром в начале координат.
    private func makeCube() -> TriangleMesh {
        let h: Double = 10
        let vertices = [
            Vec3(x: -h, y: -h, z: -h),
            Vec3(x: h, y: -h, z: -h),
            Vec3(x: h, y: h, z: -h),
            Vec3(x: -h, y: h, z: -h),
            Vec3(x: -h, y: -h, z: h),
            Vec3(x: h, y: -h, z: h),
            Vec3(x: h, y: h, z: h),
            Vec3(x: -h, y: h, z: h)
        ]

        let quads: [[UInt32]] = [
            [0, 3, 2, 1], // низ
            [4, 5, 6, 7], // верх
            [0, 1, 5, 4], // перед
            [1, 2, 6, 5], // право
            [2, 3, 7, 6], // зад
            [3, 0, 4, 7] // лево
        ]

        var indices: [UInt32] = []
        for quad in quads {
            indices.append(contentsOf: [quad[0], quad[1], quad[2]])
            indices.append(contentsOf: [quad[0], quad[2], quad[3]])
        }

        return TriangleMesh(vertices: vertices, indices: indices)
    }

    /// Сфера радиуса 10 мм с широтами и долготами.
    ///
    /// Полюса — по одной вершине, иначе получились бы вырожденные грани.
    private func makeSphere(segments: Int, rings: Int) -> TriangleMesh {
        let radius: Double = 10
        var vertices: [Vec3] = []
        var indices: [UInt32] = []

        func point(phi: Double, theta: Double) -> Vec3 {
            Vec3(
                x: radius * sin(phi) * cos(theta),
                y: radius * sin(phi) * sin(theta),
                z: radius * cos(phi)
            )
        }

        // Верхний полюс.
        vertices.append(point(phi: 0, theta: 0))
        let top = UInt32(0)

        // Кольца между полюсами (шов по долготе дублируется).
        let stride = segments + 1
        for ring in 1..<rings {
            let phi = Double(ring) / Double(rings) * .pi
            for segment in 0...segments {
                let theta = Double(segment) / Double(segments) * 2 * .pi
                vertices.append(point(phi: phi, theta: theta))
            }
        }

        // Нижний полюс.
        let bottom = UInt32(vertices.count)
        vertices.append(point(phi: .pi, theta: 0))

        func index(ring: Int, segment: Int) -> UInt32 {
            UInt32(1 + (ring - 1) * stride + segment)
        }

        // Верхний веер.
        for segment in 0..<segments {
            indices.append(contentsOf: [top, index(ring: 1, segment: segment), index(ring: 1, segment: segment + 1)])
        }

        // Квады между кольцами.
        for ring in 1..<(rings - 1) {
            for segment in 0..<segments {
                let a = index(ring: ring, segment: segment)
                let b = index(ring: ring, segment: segment + 1)
                let c = index(ring: ring + 1, segment: segment)
                let d = index(ring: ring + 1, segment: segment + 1)
                indices.append(contentsOf: [a, c, b])
                indices.append(contentsOf: [b, c, d])
            }
        }

        // Нижний веер.
        let lastRing = rings - 1
        for segment in 0..<segments {
            indices.append(contentsOf: [index(ring: lastRing, segment: segment), bottom, index(ring: lastRing, segment: segment + 1)])
        }

        return TriangleMesh(vertices: vertices, indices: indices)
    }
}
