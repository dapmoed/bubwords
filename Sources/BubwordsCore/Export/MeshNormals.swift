import Foundation

/// Нормали вершин с учётом порога излома.
///
/// Вершина делится на группы граней: грани, сходящиеся в вершине, объединяются,
/// если угол между их нормалями не превышает `creaseAngleDegrees`. Каждая группа
/// получает одну усреднённую нормаль и собственную вершину — поэтому на рёбрах
/// куба вершины разбиваются, а гладкая сфодара остаётся цельной.
///
/// - Parameters:
///   - mesh: исходная сетка;
///   - creaseAngleDegrees: порог излома в градусах.
/// - Returns: позиции, нормали и индексы новой сетки.
public func vertexNormals(
    _ mesh: TriangleMesh,
    creaseAngleDegrees: Double = 40
) -> (positions: [Vec3], normals: [Vec3], indices: [UInt32]) {
    let vertices = mesh.vertices
    let indices = mesh.indices
    let triangleCount = indices.count / 3

    guard triangleCount > 0, !vertices.isEmpty else {
        return (positions: [], normals: [], indices: [])
    }

    let threshold = max(0, creaseAngleDegrees)

    // Нормали и площади граней.
    var faceNormals: [Vec3] = []
    var faceAreas: [Double] = []
    faceNormals.reserveCapacity(triangleCount)
    faceAreas.reserveCapacity(triangleCount)

    for triangle in 0..<triangleCount {
        let base = triangle * 3
        let a = vertices[Int(indices[base])]
        let b = vertices[Int(indices[base + 1])]
        let c = vertices[Int(indices[base + 2])]

        let u = subtract(b, a)
        let v = subtract(c, a)
        let normal = cross(u, v)
        let length = magnitude(normal)

        if length > 0 {
            faceNormals.append(scale(normal, by: 1 / length))
            faceAreas.append(length / 2)
        } else {
            faceNormals.append(Vec3(x: 0, y: 0, z: 0))
            faceAreas.append(0)
        }
    }

    // Грани, сходящиеся в каждой вершине.
    var facesAtVertex: [[Int]] = Array(repeating: [], count: vertices.count)
    for triangle in 0..<triangleCount {
        let base = triangle * 3
        for corner in 0..<3 {
            let index = Int(indices[base + corner])
            guard index < facesAtVertex.count else { continue }
            facesAtVertex[index].append(triangle)
        }
    }

    // Грани по каждому ребру: ребро принадлежит двум граням, если тело замкнуто.
    var facesAtEdge: [EdgeKey: [Int]] = [:]
    for triangle in 0..<triangleCount {
        let base = triangle * 3
        let corners = [
            Int(indices[base]),
            Int(indices[base + 1]),
            Int(indices[base + 2])
        ]
        for edge in 0..<3 {
            let a = corners[edge]
            let b = corners[(edge + 1) % 3]
            facesAtEdge[EdgeKey(a: min(a, b), b: max(a, b)), default: []].append(triangle)
        }
    }

    var positions: [Vec3] = []
    var normals: [Vec3] = []
    var outputIndices: [UInt32] = []
    outputIndices.reserveCapacity(indices.count)

    // Для каждой исходной вершины — новые индексы для каждой её грани.
    var newIndexPerFace: [[Int: UInt32]] = Array(repeating: [:], count: vertices.count)

    for vertex in 0..<vertices.count {
        let incident = facesAtVertex[vertex]
        guard !incident.isEmpty else { continue }

        var localIndex: [Int: Int] = [:]
        localIndex.reserveCapacity(incident.count)
        for (offset, face) in incident.enumerated() {
            localIndex[face] = offset
        }

        // Система непересекающихся множеств по граням вершины.
        var parent = Array(0..<incident.count)

        func find(_ item: Int) -> Int {
            var root = item
            while parent[root] != root {
                root = parent[root]
            }
            var current = item
            while parent[current] != current {
                let next = parent[current]
                parent[current] = root
                current = next
            }
            return root
        }

        func union(_ first: Int, _ second: Int) {
            let rootA = find(first)
            let rootB = find(second)
            if rootA != rootB {
                parent[rootB] = rootA
            }
        }

        let corners = incident.map { face -> [Int] in
            let base = face * 3
            return [
                Int(indices[base]),
                Int(indices[base + 1]),
                Int(indices[base + 2])
            ]
        }

        for (offset, face) in incident.enumerated() {
            let faceCorners = corners[offset]
            for edge in 0..<3 {
                let a = faceCorners[edge]
                let b = faceCorners[(edge + 1) % 3]
                guard a == vertex || b == vertex else { continue }

                let key = EdgeKey(a: min(a, b), b: max(a, b))
                guard let neighbours = facesAtEdge[key] else { continue }

                for other in neighbours where other != face {
                    guard let otherLocal = localIndex[other] else { continue }
                    guard isSmooth(
                        faceNormals[face],
                        faceNormals[other],
                        thresholdDegrees: threshold
                    ) else { continue }
                    union(offset, otherLocal)
                }
            }
        }

        // Усреднённая нормаль каждой группы.
        var groupNormal: [Int: Vec3] = [:]
        for (offset, face) in incident.enumerated() {
            let root = find(offset)
            let weight = faceAreas[face]
            let contribution = scale(faceNormals[face], by: weight)
            groupNormal[root] = add(groupNormal[root] ?? Vec3(x: 0, y: 0, z: 0), contribution)
        }

        var groupIndex: [Int: UInt32] = [:]
        for (offset, face) in incident.enumerated() {
            let root = find(offset)
            if let existing = groupIndex[root] {
                newIndexPerFace[vertex][face] = existing
                continue
            }

            var normal = groupNormal[root] ?? Vec3(x: 0, y: 0, z: 0)
            let length = magnitude(normal)
            if length > 0 {
                normal = scale(normal, by: 1 / length)
            } else {
                // Вырожденная группа: берём нормаль первой грани.
                normal = faceNormals[face]
                let fallback = magnitude(normal)
                if fallback > 0 {
                    normal = scale(normal, by: 1 / fallback)
                } else {
                    normal = Vec3(x: 0, y: 0, z: 1)
                }
            }

            let newIndex = UInt32(positions.count)
            positions.append(vertices[vertex])
            normals.append(normal)
            groupIndex[root] = newIndex
            newIndexPerFace[vertex][face] = newIndex
        }
    }

    for triangle in 0..<triangleCount {
        let base = triangle * 3
        for corner in 0..<3 {
            let vertex = Int(indices[base + corner])
            guard let newIndex = newIndexPerFace[vertex][triangle] else { continue }
            outputIndices.append(newIndex)
        }
    }

    return (positions: positions, normals: normals, indices: outputIndices)
}

// MARK: - Внутренние помощники

/// Ребро сетки: пара индексов вершин в возрастающем порядке.
private struct EdgeKey: Hashable {
    let a: Int
    let b: Int
}

/// Гладкие ли грани: угол между нормалями не превышает порог.
private func isSmooth(_ first: Vec3, _ second: Vec3, thresholdDegrees: Double) -> Bool {
    let lengthA = magnitude(first)
    let lengthB = magnitude(second)
    guard lengthA > 0, lengthB > 0 else { return false }

    let cosine = dot(first, second) / (lengthA * lengthB)
    let clamped = max(-1, min(1, cosine))
    let angle = acos(clamped) * 180 / .pi
    return angle <= thresholdDegrees
}

private func subtract(_ a: Vec3, _ b: Vec3) -> Vec3 {
    Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
}

private func add(_ a: Vec3, _ b: Vec3) -> Vec3 {
    Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
}

private func scale(_ vector: Vec3, by factor: Double) -> Vec3 {
    Vec3(x: vector.x * factor, y: vector.y * factor, z: vector.z * factor)
}

private func cross(_ a: Vec3, _ b: Vec3) -> Vec3 {
    Vec3(
        x: a.y * b.z - a.z * b.y,
        y: a.z * b.x - a.x * b.z,
        z: a.x * b.y - a.y * b.x
    )
}

private func dot(_ a: Vec3, _ b: Vec3) -> Double {
    a.x * b.x + a.y * b.y + a.z * b.z
}

private func magnitude(_ vector: Vec3) -> Double {
    sqrt(vector.x * vector.x + vector.y * vector.y + vector.z * vector.z)
}
