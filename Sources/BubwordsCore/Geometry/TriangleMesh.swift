import Foundation

/// Треугольная сетка: вершины и индексы по три на треугольник.
public struct TriangleMesh: Sendable {
    public let vertices: [Vec3]
    public let indices: [UInt32]

    public init(vertices: [Vec3], indices: [UInt32]) {
        self.vertices = vertices
        self.indices = indices
    }
}

/// Статистика тела по сетке.
public struct SolidStats: Sendable, Equatable {
    public let vertexCount: Int
    public let triangleCount: Int
    public let volumeMM3: Double
    public let bounds: (min: Vec3, max: Vec3)
    public let isClosed: Bool

    public init(
        vertexCount: Int,
        triangleCount: Int,
        volumeMM3: Double,
        bounds: (min: Vec3, max: Vec3),
        isClosed: Bool
    ) {
        self.vertexCount = vertexCount
        self.triangleCount = triangleCount
        self.volumeMM3 = volumeMM3
        self.bounds = bounds
        self.isClosed = isClosed
    }

    public static func == (lhs: SolidStats, rhs: SolidStats) -> Bool {
        lhs.vertexCount == rhs.vertexCount
            && lhs.triangleCount == rhs.triangleCount
            && lhs.volumeMM3 == rhs.volumeMM3
            && lhs.bounds.min == rhs.bounds.min
            && lhs.bounds.max == rhs.bounds.max
            && lhs.isClosed == rhs.isClosed
    }
}

/// Статистика тела: объём через сумму знаковых тетраэдров, проверка замкнутости.
///
/// Сетка замкнута, если каждое направленное ребро встречается ровно один раз
/// и имеет встречное ребро (то есть каждое неориентированное ребро используется
/// дважды в противоположных направлениях).
public func solidStats(_ mesh: TriangleMesh) -> SolidStats {
    let vertices = mesh.vertices
    let indices = mesh.indices

    var volume = 0.0
    var minimum = Vec3(x: .infinity, y: .infinity, z: .infinity)
    var maximum = Vec3(x: -.infinity, y: -.infinity, z: -.infinity)

    for vertex in vertices {
        minimum.x = min(minimum.x, vertex.x)
        minimum.y = min(minimum.y, vertex.y)
        minimum.z = min(minimum.z, vertex.z)
        maximum.x = max(maximum.x, vertex.x)
        maximum.y = max(maximum.y, vertex.y)
        maximum.z = max(maximum.z, vertex.z)
    }

    if vertices.isEmpty {
        minimum = Vec3(x: 0, y: 0, z: 0)
        maximum = Vec3(x: 0, y: 0, z: 0)
    }

    var directedEdges: [Edge: Int] = [:]
    let triangleCount = indices.count / 3

    for triangle in 0..<triangleCount {
        let base = triangle * 3
        let a = Int(indices[base])
        let b = Int(indices[base + 1])
        let c = Int(indices[base + 2])

        let va = vertices[a]
        let vb = vertices[b]
        let vc = vertices[c]

        // Знаковый тетраэдр (начало координат — общий отсчёт).
        volume += (va.x * (vb.y * vc.z - vb.z * vc.y)
            - va.y * (vb.x * vc.z - vb.z * vc.x)
            + va.z * (vb.x * vc.y - vb.y * vc.x)) / 6

        directedEdges[Edge(a: a, b: b), default: 0] += 1
        directedEdges[Edge(a: b, b: c), default: 0] += 1
        directedEdges[Edge(a: c, b: a), default: 0] += 1
    }

    let isClosed = directedEdges.allSatisfy { edge, count in
        guard count == 1 else { return false }
        guard let opposite = directedEdges[Edge(a: edge.b, b: edge.a)] else { return false }
        return opposite == 1
    }

    return SolidStats(
        vertexCount: vertices.count,
        triangleCount: triangleCount,
        volumeMM3: volume,
        bounds: (min: minimum, max: maximum),
        isClosed: isClosed
    )
}

/// Направленное ребро сетки (пара индексов вершин).
private struct Edge: Hashable {
    let a: Int
    let b: Int
}
