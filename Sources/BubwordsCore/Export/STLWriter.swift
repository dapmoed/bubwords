import Foundation

/// Ошибки чтения и записи STL.
public enum STLError: Error, Equatable {
    /// Файл слишком короткий для бинарного STL.
    case fileTooShort
    /// Число треугольников в заголовке не совпадает с длиной файла.
    case invalidTriangleCount(expected: Int, actual: Int)
}

/// Записывает сетку в бинарный STL (80 байт заголовка, счётчик, записи по 50 байт).
///
/// Нормаль грани вычисляется по её вершинам и нормализуется; при вырожденной
/// грани пишется нулевая нормаль.
public func writeSTL(_ mesh: TriangleMesh, to url: URL) throws {
    var data = Data()

    // 80-байтный заголовок: подпись и нули.
    let signature = Array("bubwords binary STL".utf8)
    data.append(contentsOf: signature + [UInt8](repeating: 0, count: max(0, 80 - signature.count)))

    let triangleCount = mesh.indices.count / 3
    var count = UInt32(triangleCount).littleEndian
    withUnsafeBytes(of: &count) { data.append(contentsOf: $0) }

    let vertices = mesh.vertices
    for triangle in 0..<triangleCount {
        let base = triangle * 3
        let a = vertices[Int(mesh.indices[base])]
        let b = vertices[Int(mesh.indices[base + 1])]
        let c = vertices[Int(mesh.indices[base + 2])]

        let ux = b.x - a.x
        let uy = b.y - a.y
        let uz = b.z - a.z
        let vx = c.x - a.x
        let vy = c.y - a.y
        let vz = c.z - a.z
        var nx = uy * vz - uz * vy
        var ny = uz * vx - ux * vz
        var nz = ux * vy - uy * vx
        let length = (nx * nx + ny * ny + nz * nz).squareRoot()
        if length > 0 {
            nx /= length
            ny /= length
            nz /= length
        } else {
            nx = 0
            ny = 0
            nz = 0
        }

        for value in [nx, ny, nz, a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z] {
            var bits = Float(value).bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }

        var attribute: UInt16 = 0
        withUnsafeBytes(of: &attribute) { data.append(contentsOf: $0) }
    }

    try data.write(to: url)
}

/// Читает бинарный STL в сетку.
///
/// Каждый треугольник даёт три вершины (без объединения совпадающих), поэтому
/// число треугольников и объём сохраняются, а вершины могут дублироваться.
public func readSTL(_ url: URL) throws -> TriangleMesh {
    let data = try Data(contentsOf: url)

    guard data.count >= 84 else {
        throw STLError.fileTooShort
    }

    let countBytes = data[80..<84]
    let count = countBytes.withUnsafeBytes { raw -> UInt32 in
        UInt32(littleEndian: raw.loadUnaligned(as: UInt32.self))
    }
    let triangleCount = Int(count)
    let expectedSize = 84 + 50 * triangleCount
    guard data.count == expectedSize else {
        throw STLError.invalidTriangleCount(expected: triangleCount, actual: (data.count - 84) / 50)
    }

    var vertices: [Vec3] = []
    var indices: [UInt32] = []
    vertices.reserveCapacity(triangleCount * 3)
    indices.reserveCapacity(triangleCount * 3)

    var offset = 84
    for _ in 0..<triangleCount {
        // Нормаль (12 байт) пропускаем — она вычисляется заново.
        let base = offset + 12
        for corner in 0..<3 {
            let pointOffset = base + corner * 12
            let x = float(at: data, offset: pointOffset)
            let y = float(at: data, offset: pointOffset + 4)
            let z = float(at: data, offset: pointOffset + 8)
            vertices.append(Vec3(x: x, y: y, z: z))
            indices.append(UInt32(vertices.count - 1))
        }
        offset += 50
    }

    return TriangleMesh(vertices: vertices, indices: indices)
}

/// `Float` из четырёх байт в порядке little endian.
private func float(at data: Data, offset: Int) -> Double {
    let bits = data[offset..<(offset + 4)].withUnsafeBytes { raw -> UInt32 in
        UInt32(littleEndian: raw.loadUnaligned(as: UInt32.self))
    }
    return Double(Float(bitPattern: bits))
}
