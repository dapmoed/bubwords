import Foundation

/// Виды процедурных узоров орнамента.
public enum PatternKind: String, CaseIterable, Sendable, Codable {
    case waves
    case stripes
    case dots
    case honeycomb
    case stars
    case hearts
}

/// Генерирует бесшовный процедурный узор.
///
/// Узор — это набор замкнутых полигонов в квадрате `sizeMM × sizeMM` с центром
/// в начале координат: по X и Y от `-sizeMM / 2` до `+sizeMM / 2`.
/// Мотивы, пересекающие границу квадрата, продолжаются на противоположной
/// стороне, поэтому тайл можно укладывать рядом без видимого шва.
///
/// - Parameters:
///   - kind: вид узора;
///   - sizeMM: сторона квадрата узора в миллиметрах;
///   - seed: зерно генератора: одинаковое зерно даёт одинаковый узор.
///
/// - Returns: форма орнамента с контурами в миллиметрах.
public func patternOrnament(
    _ kind: PatternKind,
    sizeMM: Double = 100,
    seed: UInt64 = 0
) -> OrnamentShape {
    let side = max(sizeMM, 0.1)
    let half = side / 2
    var random = SplitMix64(seed: seed &+ patternSeedSalt(kind))

    let motifs: [[Vec2]]
    switch kind {
    case .stripes:
        motifs = stripeMotifs(side: side, half: half, random: &random)
    case .waves:
        motifs = waveMotifs(side: side, half: half, random: &random)
    case .dots:
        motifs = dotMotifs(side: side, half: half, random: &random)
    case .honeycomb:
        motifs = honeycombMotifs(side: side, half: half)
    case .stars:
        motifs = starMotifs(side: side, half: half, random: &random)
    case .hearts:
        motifs = heartMotifs(side: side, half: half, random: &random)
    }

    let contours = periodicContours(motifs, side: side)
    return OrnamentShape(contours: contours, bounds: ornamentBounds(of: contours))
}

// MARK: - Мотивы

/// Параллельные полосы: ширина полосы подобрана так, чтобы полосы
/// занимали примерно половину квадрата.
private func stripeMotifs(side: Double, half: Double, random: inout SplitMix64) -> [[Vec2]] {
    let period = side / 6
    // Доля покрытия полосами: от 47% до 53% — всегда внутри требуемых 45–55%.
    let coverage = 0.47 + 0.06 * random.unit()
    let width = coverage * period

    var motifs: [[Vec2]] = []
    // Полосы центрируются в точках k·period. Крайние (k = ±3) приходятся на
    // границы квадрата и обрезаются — так узор продолжается в соседний тайл.
    // В базовый список входит только одна половина периода: полоса на верхней
    // границе получается периодической копией полосы на нижней.
    for index in -3...2 {
        let centerY = Double(index) * period
        motifs.append([
            Vec2(x: -half, y: centerY - width / 2),
            Vec2(x: half, y: centerY - width / 2),
            Vec2(x: half, y: centerY + width / 2),
            Vec2(x: -half, y: centerY + width / 2)
        ])
    }
    return motifs
}

/// Полосы с синусоидальной кромкой.
private func waveMotifs(side: Double, half: Double, random: inout SplitMix64) -> [[Vec2]] {
    let period = side / 6
    let coverage = 0.47 + 0.06 * random.unit()
    let width = coverage * period
    let amplitude = 0.15 * period
    let phase = random.unit() * 2 * .pi
    let waves = 3

    var motifs: [[Vec2]] = []
    // Как и у полос, в базовый список входит только половина периода:
    // полоса на верхней границе получается периодической копией нижней.
    // Фаза волны у всех полос одинаковая — иначе шов по Y был бы виден.
    for index in -3...2 {
        let centerY = Double(index) * period
        motifs.append(waveBandMotif(
            centerY: centerY,
            bandWidth: width,
            amplitude: amplitude,
            waves: waves,
            phase: phase,
            half: half,
            samples: 96
        ))
    }
    return motifs
}

/// Круги по сетке со случайным радиусом.
private func dotMotifs(side: Double, half: Double, random: inout SplitMix64) -> [[Vec2]] {
    let count = 6
    let step = side / Double(count)

    var motifs: [[Vec2]] = []
    for row in 0..<count {
        for column in 0..<count {
            let center = Vec2(
                x: -half + Double(column) * step,
                y: -half + Double(row) * step
            )
            // Радиус меньше половины шага сетки: круги не пересекаются.
            let radius = step * (0.18 + 0.26 * random.unit())
            motifs.append(circleMotif(center: center, radius: radius))
        }
    }
    return motifs
}

/// Шестиугольные кольца (соты).
private func honeycombMotifs(side: Double, half: Double) -> [[Vec2]] {
    let columns = 6
    let rows = 6
    let stepX = side / Double(columns)
    let stepY = side / Double(rows)
    let outerRadius = 0.45 * stepX
    let innerRadius = 0.55 * outerRadius
    // Отступ центра ячейки от границы: внешний шестиугольник пересекает
    // границу, а внутренняя дырка остаётся целиком внутри квадрата.
    let inset = 0.30 * stepX

    var motifs: [[Vec2]] = []
    for row in 0..<rows {
        let rowOffset = row.isMultiple(of: 2) ? 0.0 : stepX / 2
        for column in 0..<columns {
            let center = Vec2(
                x: -half + inset + rowOffset + Double(column) * stepX,
                y: -half + inset + Double(row) * stepY
            )
            // Внешний шестиугольник — против часовой стрелки, дырка — по часовой.
            motifs.append(hexagonMotif(center: center, radius: outerRadius, clockwise: false))
            motifs.append(hexagonMotif(center: center, radius: innerRadius, clockwise: true))
        }
    }
    return motifs
}

/// Пятиконечные звёзды.
private func starMotifs(side: Double, half: Double, random: inout SplitMix64) -> [[Vec2]] {
    let count = 4
    let step = side / Double(count)

    var motifs: [[Vec2]] = []
    for row in 0..<count {
        for column in 0..<count {
            let center = Vec2(
                x: -half + Double(column) * step,
                y: -half + Double(row) * step
            )
            // Внешний радиус меньше половины шага: звёзды не пересекаются.
            let radius = step * (0.28 + 0.16 * random.unit())
            let rotation = random.unit() * 2 * .pi
            motifs.append(starMotif(center: center, radius: radius, rotation: rotation))
        }
    }
    return motifs
}

/// Сердца.
private func heartMotifs(side: Double, half: Double, random: inout SplitMix64) -> [[Vec2]] {
    let count = 4
    let step = side / Double(count)

    var motifs: [[Vec2]] = []
    for row in 0..<count {
        for column in 0..<count {
            let center = Vec2(
                x: -half + Double(column) * step,
                y: -half + Double(row) * step
            )
            let radius = step * (0.30 + 0.14 * random.unit())
            // Небольшой наклон: сердце должно читаться как сердце.
            let rotation = (random.unit() - 0.5) * 0.6
            motifs.append(heartMotif(center: center, radius: radius, rotation: rotation))
        }
    }
    return motifs
}

// MARK: - Примитивы

/// Круг из `segments` сегментов.
private func circleMotif(center: Vec2, radius: Double, segments: Int = 28) -> [Vec2] {
    (0..<segments).map { index in
        let angle = 2 * .pi * Double(index) / Double(segments)
        return Vec2(
            x: center.x + radius * cos(angle),
            y: center.y + radius * sin(angle)
        )
    }
}

/// Шестиугольник с вершиной сверху (pointy-top).
private func hexagonMotif(center: Vec2, radius: Double, clockwise: Bool) -> [Vec2] {
    var points: [Vec2] = []
    for index in 0..<6 {
        let angle = .pi / 2 + .pi / 3 * Double(index)
        points.append(Vec2(
            x: center.x + radius * cos(angle),
            y: center.y + radius * sin(angle)
        ))
    }
    return clockwise ? points.reversed() : points
}

/// Пятиконечная звезда.
private func starMotif(center: Vec2, radius: Double, rotation: Double, points: Int = 5) -> [Vec2] {
    var result: [Vec2] = []
    for index in 0..<(points * 2) {
        let angle = rotation + .pi * Double(index) / Double(points)
        let currentRadius = index.isMultiple(of: 2) ? radius : radius * 0.42
        result.append(Vec2(
            x: center.x + currentRadius * cos(angle),
            y: center.y + currentRadius * sin(angle)
        ))
    }
    return result
}

/// Сердце по классической параметрической кривой.
private func heartMotif(center: Vec2, radius: Double, rotation: Double, samples: Int = 64) -> [Vec2] {
    var points: [Vec2] = []
    for index in 0..<samples {
        let t = 2 * .pi * Double(index) / Double(samples)
        let x = 16 * pow(sin(t), 3)
        let y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
        points.append(Vec2(x: x, y: y))
    }

    let maxRadius = points.map { hypot($0.x, $0.y) }.max() ?? 1
    let scale = radius / maxRadius
    let cosRotation = cos(rotation)
    let sinRotation = sin(rotation)

    var result: [Vec2] = []
    for point in points {
        let x = point.x * scale
        let y = point.y * scale
        result.append(Vec2(
            x: center.x + x * cosRotation - y * sinRotation,
            y: center.y + x * sinRotation + y * cosRotation
        ))
    }
    // Сердце должно идти против часовой стрелки.
    return OrnamentShape.signedArea(result) < 0 ? result.reversed() : result
}

/// Полоса с синусоидальными нижней и верхней кромками.
private func waveBandMotif(
    centerY: Double,
    bandWidth: Double,
    amplitude: Double,
    waves: Int,
    phase: Double,
    half: Double,
    samples: Int
) -> [Vec2] {
    func edge(at x: Double, offset: Double) -> Double {
        // Целое число волн на ширину тайла — кромка совпадает на стыке.
        let progress = (x + half) / (2 * half)
        return centerY + offset
            + amplitude * sin(2 * .pi * Double(waves) * progress + phase)
    }

    var points: [Vec2] = []
    for index in 0...samples {
        let x = -half + (2 * half) * Double(index) / Double(samples)
        points.append(Vec2(x: x, y: edge(at: x, offset: -bandWidth / 2)))
    }
    for index in stride(from: samples, through: 0, by: -1) {
        let x = -half + (2 * half) * Double(index) / Double(samples)
        points.append(Vec2(x: x, y: edge(at: x, offset: bandWidth / 2)))
    }
    return points
}

// MARK: - Периодизация и обрезка по квадрату

/// Превращает набор мотивов в контуры узора.
///
/// Каждый мотив выкладывается по решётке с шагом `side`, то есть попадает в
/// квадрат вместе со своими соседями по краям. Так мотив, пересекающий
/// границу, продолжается на противоположной стороне — узор бесшовный.
private func periodicContours(_ motifs: [[Vec2]], side: Double) -> [[Vec2]] {
    let half = side / 2
    let offsets = [-side, 0.0, side]
    var contours: [[Vec2]] = []

    for motif in motifs {
        for offsetX in offsets {
            for offsetY in offsets {
                let moved = motif.map { Vec2(x: $0.x + offsetX, y: $0.y + offsetY) }
                for piece in clipToSquare(moved, half: half) {
                    let cleaned = removeDuplicateVertices(piece)
                    guard cleaned.count >= 3 else { continue }
                    guard abs(OrnamentShape.signedArea(cleaned)) > 1e-9 else { continue }
                    contours.append(cleaned)
                }
            }
        }
    }
    return contours
}

/// Обрезает многоугольник по квадрату `[-half, half] × [-half, half]`.
///
/// Многоугольник может распасться на несколько частей: каждая возвращается
/// отдельным куском.
private func clipToSquare(_ polygon: [Vec2], half: Double) -> [[Vec2]] {
    guard polygon.count >= 3 else { return [] }

    let planes: [(Vec2) -> Double] = [
        { $0.x + half },
        { half - $0.x },
        { $0.y + half },
        { half - $0.y }
    ]

    var pieces: [[Vec2]] = [polygon]
    for plane in planes {
        var clipped: [[Vec2]] = []
        for piece in pieces {
            clipped.append(contentsOf: clipByHalfPlane(piece, distance: plane))
        }
        pieces = clipped
        if pieces.isEmpty { return [] }
    }
    return pieces
}

/// Обрезает многоугольник по полуплоскости `distance(point) >= 0`.
///
/// Точки на границе считаются внутренними. Если линия пересекает контур в
/// нескольких местах, возвращается несколько отдельных кусков: каждый —
/// цепочка внутренних вершин вместе с точками пересечения.
private func clipByHalfPlane(_ polygon: [Vec2], distance: (Vec2) -> Double) -> [[Vec2]] {
    guard polygon.count >= 3 else { return [] }

    // Расширенный обход: в список вершин добавляются точки пересечения с
    // прямой, поэтому каждая внутренняя цепочка ограничена двумя пересечениями.
    var augmented: [Vec2] = []
    let count = polygon.count
    for index in 0..<count {
        let a = polygon[index]
        let b = polygon[(index + 1) % count]
        augmented.append(a)

        let distanceA = distance(a)
        let distanceB = distance(b)
        if (distanceA >= 0) != (distanceB >= 0),
           let crossing = crossingPoint(a, b, distanceA, distanceB) {
            augmented.append(crossing)
        }
    }

    let total = augmented.count
    var inside = [Bool](repeating: false, count: total)
    for index in 0..<total {
        inside[index] = distance(augmented[index]) >= 0
    }

    // Обход начинаем с перехода извне внутрь, иначе цепочка разорвётся.
    var start = 0
    for index in 0..<total where !inside[index] && inside[(index + 1) % total] {
        start = (index + 1) % total
        break
    }

    var pieces: [[Vec2]] = []
    var current: [Vec2] = []
    for offset in 0..<total {
        let index = (start + offset) % total
        if inside[index] {
            current.append(augmented[index])
        } else {
            if current.count >= 3 { pieces.append(current) }
            current = []
        }
    }
    if current.count >= 3 { pieces.append(current) }
    return pieces
}

/// Точка пересечения отрезка с границей полуплоскости.
private func crossingPoint(_ a: Vec2, _ b: Vec2, _ distanceA: Double, _ distanceB: Double) -> Vec2? {
    let denominator = distanceA - distanceB
    guard abs(denominator) > 1e-15 else { return nil }
    let t = distanceA / denominator
    guard t.isFinite else { return nil }
    return Vec2(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
}

/// Убирает подряд идущие совпадающие точки.
private func removeDuplicateVertices(_ polygon: [Vec2]) -> [Vec2] {
    var result: [Vec2] = []
    for point in polygon {
        if let last = result.last, last.x == point.x, last.y == point.y {
            continue
        }
        result.append(point)
    }
    if result.count > 1,
       let first = result.first,
       let last = result.last,
       first.x == last.x,
       first.y == last.y {
        result.removeLast()
    }
    return result
}

// MARK: - Генератор случайных чисел

/// Детерминированный генератор SplitMix64.
///
/// Системный генератор не используется: узор должен воспроизводиться по seed.
private struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Случайное число в диапазоне `[0, 1)`.
    mutating func unit() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }
}

/// Соль зерна, чтобы разные виды узоров не совпадали при одном seed.
private func patternSeedSalt(_ kind: PatternKind) -> UInt64 {
    var hash: UInt64 = 1_469_598_103_934_665_603
    for byte in kind.rawValue.utf8 {
        hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
    }
    return hash
}
