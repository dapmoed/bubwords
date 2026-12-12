import Foundation

/// Двумерный вектор в миллиметрах.
public struct Vec2: Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Трёхмерный вектор в миллиметрах.
public struct Vec3: Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// Прямоугольник на плоскости (в миллиметрах).
public struct Rect2: Hashable, Sendable, Codable {
    public var min: Vec2
    public var max: Vec2

    public init(min: Vec2, max: Vec2) {
        self.min = min
        self.max = max
    }

    public var width: Double { max.x - min.x }

    public var height: Double { max.y - min.y }

    public var center: Vec2 {
        Vec2(x: (min.x + max.x) / 2, y: (min.y + max.y) / 2)
    }
}
