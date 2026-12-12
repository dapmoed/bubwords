import Foundation

/// Предупреждение о том, что модель печатать неудобно или невозможно.
public enum PrintWarning: Sendable, Equatable {
    /// Слово не помещается на стол по ширине или глубине.
    case doesNotFitPlate(needed: Vec2, plate: Vec2)
    /// Модель выше стола принтера.
    case tooTall(neededMM: Double, limitMM: Double)
    /// Орнамент целиком вне буквы — печатать нечего.
    case ornamentEmpty(letterIndex: Int)
    /// У орнамента слишком тонкие детали.
    case ornamentThinFeatures(letterIndex: Int, minWidthMM: Double)
    /// Орнамент выходит за контур буквы.
    case ornamentOutsideLetter(letterIndex: Int)
    /// Рельеф слишком мелкий.
    case reliefShallow(letterIndex: Int, depthMM: Double)
    /// Слишком тонкий штрих буквы.
    case strokeTooThin(letterIndex: Int, minStrokeMM: Double)
}

/// Пороги пригодности к печати.
///
/// `nozzleMM` — диаметр сопла (0,4 мм): детали тоньше двух сопел
/// сопла принтер не печатает надёжно. `minFeatureMM` — минимальная
/// ширина детали, `minReliefDepthMM` — минимальная глубина рельефа.
public struct PrintabilityLimits: Sendable, Equatable {
    /// Диаметр сопла, мм.
    public var nozzleMM: Double = 0.4
    /// Минимальная ширина детали, мм.
    public var minFeatureMM: Double = 1.2
    /// Минимальная глубина рельефа, мм.
    public var minReliefDepthMM: Double = 0.4

    public init(
        nozzleMM: Double = 0.4,
        minFeatureMM: Double = 1.2,
        minReliefDepthMM: Double = 0.4
    ) {
        self.nozzleMM = nozzleMM
        self.minFeatureMM = minFeatureMM
        self.minReliefDepthMM = minReliefDepthMM
    }
}

/// Проверяет проект перед печатью и возвращает список предупреждений.
///
/// Координаты всех переданных контуров должны быть в одной системе:
/// `outlines` — контуры глифов в системе глифа (начало координат —
/// начало глифа, базовая линия y = 0), `ornaments` — орнаменты,
/// уже поставленные на букву (то есть после `transformed(...)`),
/// `footprints` — следы орнаментов на букве (после обрезки по краю).
///
/// `outlines` может быть построен либо по порядку букв раскладки, либо по
/// индексам букв в исходном тексте — если число контуров совпадает с числом
/// букв, берётся первый вариант, иначе второй. `ornaments` и `footprints`
/// ключуются индексом буквы в исходном тексте, как и `Project.ornaments`.
///
/// Тонкие детали ищутся сравнением площади области с площадью той же
/// области, сжатой на `minFeatureMM / 2`: если после сжатия остаётся
/// меньше 30 % площади, деталь тоньше минимальной и не печатается.
public func printabilityWarnings(
    project: Project,
    layout: WordLayout,
    outlines: [GlyphOutline],
    ornaments: [Int: OrnamentShape],
    footprints: [Int: [[Vec2]]],
    limits: PrintabilityLimits = .init()
) -> [PrintWarning] {
    let plate = Plate.bambuP1S
    var warnings: [PrintWarning] = []

    // Слово помещается на стол?
    let needed = Vec2(x: layout.bounds.width, y: layout.bounds.height)
    let plateSize = Vec2(x: plate.widthMM, y: plate.depthMM)
    if needed.x > plateSize.x || needed.y > plateSize.y {
        warnings.append(.doesNotFitPlate(needed: needed, plate: plateSize))
    }

    // Модель выше стола? Выпуклый рельеф добавляет высоты, вдавленный — нет.
    let reliefHeight = project.relief.mode == .emboss ? project.relief.depthMM : 0
    let modelHeight = project.shape.thicknessMM + reliefHeight
    if modelHeight > plate.heightMM {
        warnings.append(.tooTall(neededMM: modelHeight, limitMM: plate.heightMM))
    }

    // Штрих буквы: не слишком ли тонкий?
    let shrink = limits.minFeatureMM / 2
    for (position, letter) in layout.letters.enumerated() {
        guard let outline = outline(
            for: letter,
            at: position,
            letters: layout.letters,
            outlines: outlines
        ) else { continue }
        let contours = outline.contours.filter { $0.count >= 3 }
        guard !contours.isEmpty else { continue }
        guard let grid = RegionGrid(contours: contours) else { continue }

        let total = grid.insideCount
        guard total > 0 else { continue }
        let squeezed = grid.insideCount(clearanceAtLeast: shrink)
        if Double(squeezed) < 0.3 * Double(total) {
            let width = grid.minimumFeatureWidth() ?? limits.minFeatureMM
            warnings.append(.strokeTooThin(letterIndex: letter.index, minStrokeMM: width))
        }
    }

    // Орнаменты и рельеф на буквах.
    let indices = Set(ornaments.keys).union(footprints.keys).sorted()
    for index in indices {
        if project.relief.depthMM < limits.minReliefDepthMM {
            warnings.append(.reliefShallow(letterIndex: index, depthMM: project.relief.depthMM))
        }

        // След орнамента: нет ли слишком тонких деталей.
        if let footprint = footprints[index] {
            let contours = footprint.filter { $0.count >= 3 }
            if !contours.isEmpty, let grid = RegionGrid(contours: contours) {
                let total = grid.insideCount
                if total > 0 {
                    let squeezed = grid.insideCount(clearanceAtLeast: shrink)
                    if Double(squeezed) < 0.3 * Double(total) {
                        let width = grid.minimumFeatureWidth() ?? limits.minFeatureMM
                        warnings.append(
                            .ornamentThinFeatures(letterIndex: index, minWidthMM: width)
                        )
                    }
                }
            }
        }

        // Положение орнамента относительно буквы.
        guard let ornament = ornaments[index] else { continue }
        let ornamentContours = ornament.contours.filter { $0.count >= 3 }
        guard !ornamentContours.isEmpty else {
            warnings.append(.ornamentEmpty(letterIndex: index))
            continue
        }
        guard let letterContours = letterContours(
            for: index,
            letters: layout.letters,
            outlines: outlines
        ) else { continue }

        let share = overlapShare(of: ornamentContours, with: letterContours)
        if share <= emptyShareThreshold {
            warnings.append(.ornamentEmpty(letterIndex: index))
        } else if share < 0.99 {
            warnings.append(.ornamentOutsideLetter(letterIndex: index))
        }
    }

    return warnings
}

/// Доля площади орнамента, меньше которой орнамент считается пустым.
private let emptyShareThreshold = 0.005

// MARK: - Сообщения

/// Текст предупреждения для интерфейса (на русском).
public func message(for warning: PrintWarning) -> String {
    switch warning {
    case let .doesNotFitPlate(needed, plate):
        return """
        Слово не помещается на стол: нужно \(formatMM(needed.x)) × \(formatMM(needed.y)) мм, \
        на столе доступно \(formatMM(plate.x)) × \(formatMM(plate.y)) мм.
        """
    case let .tooTall(needed, limit):
        return """
        Модель выше стола принтера: высота \(formatMM(needed)) мм при высоте стола \(formatMM(limit)) мм.
        """
    case let .ornamentEmpty(index):
        return "Орнамент на букве № \(index) целиком вне буквы — напечатать его нельзя."
    case let .ornamentThinFeatures(index, width):
        return "У орнамента на букве № \(index) слишком тонкие детали: около \(formatMM(width)) мм."
    case let .ornamentOutsideLetter(index):
        return "Орнамент на букве № \(index) выходит за контур буквы."
    case let .reliefShallow(index, depth):
        return "Рельеф на букве № \(index) слишком мелкий: \(formatMM(depth)) мм."
    case let .strokeTooThin(index, width):
        return "Слишком тонкий штрих буквы № \(index): около \(formatMM(width)) мм."
    }
}

/// Число в миллиметрах в русской записи: запятая вместо точки.
private func formatMM(_ value: Double) -> String {
    var text = String(format: "%.2f", value)
    if text.hasSuffix("0") { text.removeLast() }
    if text.hasSuffix(".") { text.removeLast() }
    return text.replacingOccurrences(of: ".", with: ",")
}

// MARK: - Связь букв с контурами

/// Контур глифа для буквы.
///
/// `outlines` может быть построен либо по порядку букв раскладки, либо по
/// индексам букв в исходном тексте. Если число контуров совпадает с числом
/// букв — берём по порядку, иначе — по индексу буквы в тексте.
private func outline(
    for letter: LetterPlacement,
    at position: Int,
    letters: [LetterPlacement],
    outlines: [GlyphOutline]
) -> GlyphOutline? {
    if outlines.count == letters.count, position < outlines.count {
        return outlines[position]
    }
    if letter.index < outlines.count {
        return outlines[letter.index]
    }
    if position < outlines.count {
        return outlines[position]
    }
    return nil
}

/// Контуры глифа буквы с заданным индексом в исходном тексте.
private func letterContours(
    for index: Int,
    letters: [LetterPlacement],
    outlines: [GlyphOutline]
) -> [[Vec2]]? {
    guard let position = letters.firstIndex(where: { $0.index == index }) else { return nil }
    guard let outline = outline(
        for: letters[position],
        at: position,
        letters: letters,
        outlines: outlines
    ) else { return nil }
    let contours = outline.contours.filter { $0.count >= 3 }
    return contours.isEmpty ? nil : contours
}

// MARK: - Пересечения контуров

/// Интервалы горизонтального сечения области (even-odd).
private func scanIntervals(_ contours: [[Vec2]], y: Double) -> [(Double, Double)] {
    var crossings: [Double] = []
    for contour in contours where contour.count >= 3 {
        for index in contour.indices {
            let a = contour[index]
            let b = contour[(index + 1) % contour.count]
            // Полуоткрытое правило: вершина считается один раз.
            if (a.y <= y) != (b.y <= y) {
                let t = (y - a.y) / (b.y - a.y)
                crossings.append(a.x + t * (b.x - a.x))
            }
        }
    }
    crossings.sort()

    var intervals: [(Double, Double)] = []
    var index = 0
    while index + 1 < crossings.count {
        intervals.append((crossings[index], crossings[index + 1]))
        index += 2
    }
    return intervals
}

/// Доля площади области `contours`, попавшая в `letter`.
private func overlapShare(of contours: [[Vec2]], with letter: [[Vec2]]) -> Double {
    let step = 0.05
    guard let bounds = unionBounds(contours, letter) else { return 0 }

    var ornamentArea = 0.0
    var overlapArea = 0.0
    var y = bounds.min.y + step / 2
    while y < bounds.max.y {
        let ornamentIntervals = scanIntervals(contours, y: y)
        let letterIntervals = scanIntervals(letter, y: y)

        var ornamentLength = 0.0
        for interval in ornamentIntervals {
            ornamentLength += interval.1 - interval.0
        }
        var overlapLength = 0.0
        for ornamentInterval in ornamentIntervals {
            for letterInterval in letterIntervals {
                let start = max(ornamentInterval.0, letterInterval.0)
                let end = min(ornamentInterval.1, letterInterval.1)
                if end > start { overlapLength += end - start }
            }
        }

        ornamentArea += ornamentLength * step
        overlapArea += overlapLength * step
        y += step
    }

    guard ornamentArea > 0 else { return 0 }
    return overlapArea / ornamentArea
}

/// Габариты двух наборов контуров вместе.
private func unionBounds(_ first: [[Vec2]], _ second: [[Vec2]]) -> Rect2? {
    var minimum = Vec2(x: .infinity, y: .infinity)
    var maximum = Vec2(x: -.infinity, y: -.infinity)
    for contour in first + second {
        for point in contour {
            minimum.x = min(minimum.x, point.x)
            minimum.y = min(minimum.y, point.y)
            maximum.x = max(maximum.x, point.x)
            maximum.y = max(maximum.y, point.y)
        }
    }
    guard minimum.x <= maximum.x, minimum.y <= maximum.y else { return nil }
    return Rect2(min: minimum, max: maximum)
}

// MARK: - Сетка области

/// Область, разложенная на квадратные клетки, с расстоянием от каждой
/// клетки до границы области.
///
/// По этим расстояниям считается площадь области после сжатия на заданное
/// число миллиметров: остаются только клетки, отстоящие от границы не
/// меньше чем на это число.
private struct RegionGrid {
    /// Шаг сетки, мм.
    let cell: Double
    /// Число столбцов и строк.
    let cols: Int
    let rows: Int
    /// Принадлежность клеток области.
    let inside: [Bool]
    /// Расстояние от клетки до границы области, мм.
    let clearance: [Double]

    /// Количество клеток внутри области.
    var insideCount: Int {
        inside.reduce(0) { $0 + ($1 ? 1 : 0) }
    }

    /// Количество клеток внутри области, отстоящих от границы не меньше
    /// чем на `distance` миллиметров.
    func insideCount(clearanceAtLeast distance: Double) -> Int {
        var count = 0
        for index in inside.indices where inside[index] {
            if clearance[index] >= distance { count += 1 }
        }
        return count
    }

    /// Примерная ширина самой тонкой детали области, мм.
    ///
    /// Ищутся локальные максимумы расстояния до границы — точки
    /// «медиальной оси», на которых ширина детали равна удвоенному
    /// расстоянию.
    func minimumFeatureWidth() -> Double? {
        var best: Double?
        for row in 0..<rows {
            for col in 0..<cols {
                let index = row * cols + col
                guard inside[index] else { continue }
                let value = clearance[index]
                guard value >= cell else { continue }

                var isMaximum = true
                for rowOffset in -1...1 {
                    for colOffset in -1...1 {
                        let neighbourRow = row + rowOffset
                        let neighbourCol = col + colOffset
                        guard neighbourRow >= 0, neighbourRow < rows,
                              neighbourCol >= 0, neighbourCol < cols else { continue }
                        let neighbour = clearance[neighbourRow * cols + neighbourCol]
                        if neighbour > value + 1e-12 { isMaximum = false }
                    }
                }
                guard isMaximum else { continue }

                let width = 2 * value
                if best == nil || width < best! { best = width }
            }
        }
        return best
    }

    /// Строит сетку области по набору контуров.
    init?(contours: [[Vec2]]) {
        guard let bounds = RegionGrid.bounds(of: contours) else { return nil }
        let maxDimension = max(bounds.width, bounds.height)
        guard maxDimension > 0 else { return nil }

        // Шаг подбирается так, чтобы сетка не была больше 600 клеток
        // по длинной стороне, но и не мельче 0,05 мм.
        let step = min(0.25, max(0.05, maxDimension / 600))
        let columnCount = max(1, Int((bounds.width / step).rounded(.up)))
        let rowCount = max(1, Int((bounds.height / step).rounded(.up)))

        // Клетки внутри области: горизонтальные сечения области.
        var inside = [Bool](repeating: false, count: columnCount * rowCount)
        var boundary = [Bool](repeating: false, count: columnCount * rowCount)
        for row in 0..<rowCount {
            let y = bounds.min.y + (Double(row) + 0.5) * step
            for interval in scanIntervals(contours, y: y) {
                let firstColumn = max(0, Int(((interval.0 - bounds.min.x) / step).rounded(.down)))
                let lastColumn = min(
                    columnCount - 1,
                    Int(((interval.1 - bounds.min.x) / step).rounded(.up)) - 1
                )
                guard firstColumn <= lastColumn else { continue }

                var firstInside: Int?
                var lastInside = 0
                for col in firstColumn...lastColumn {
                    let x = bounds.min.x + (Double(col) + 0.5) * step
                    guard x >= interval.0, x <= interval.1 else { continue }
                    inside[row * columnCount + col] = true
                    if firstInside == nil { firstInside = col }
                    lastInside = col
                }
                // Крайние клетки сечения лежат на границе области.
                if let firstInside {
                    boundary[row * columnCount + firstInside] = true
                    boundary[row * columnCount + lastInside] = true
                }
            }
        }

        // Верхняя и нижняя границы: клетки, у которых сосед по вертикали
        // вне области.
        for row in 0..<(rowCount - 1) {
            for col in 0..<columnCount {
                let index = row * columnCount + col
                let below = index + columnCount
                if inside[index] != inside[below] {
                    boundary[index] = true
                    boundary[below] = true
                }
            }
        }
        let boundaryCells = boundary.indices.filter { boundary[$0] }

        // Точное расстояние до границы для клеток у края области.
        let edges = RegionGrid.edges(of: contours)
        var distances = [Double](repeating: .infinity, count: columnCount * rowCount)
        for index in boundaryCells {
            let row = index / columnCount
            let col = index % columnCount
            let point = Vec2(
                x: bounds.min.x + (Double(col) + 0.5) * step,
                y: bounds.min.y + (Double(row) + 0.5) * step
            )
            let distance = RegionGrid.distance(to: edges, from: point)
            distances[index] = min(distances[index], distance / step)
        }

        // Расстояние до границы для остальных клеток (шахматная метрика).
        let diagonal = 2.0.squareRoot()
        for row in 0..<rowCount {
            for col in 0..<columnCount {
                let index = row * columnCount + col
                var value = distances[index]
                if col > 0 { value = min(value, distances[index - 1] + 1) }
                if row > 0 { value = min(value, distances[index - columnCount] + 1) }
                if col > 0, row > 0 {
                    value = min(value, distances[index - columnCount - 1] + diagonal)
                }
                if col + 1 < columnCount, row > 0 {
                    value = min(value, distances[index - columnCount + 1] + diagonal)
                }
                distances[index] = value
            }
        }
        for row in stride(from: rowCount - 1, through: 0, by: -1) {
            for col in stride(from: columnCount - 1, through: 0, by: -1) {
                let index = row * columnCount + col
                var value = distances[index]
                if col + 1 < columnCount { value = min(value, distances[index + 1] + 1) }
                if row + 1 < rowCount { value = min(value, distances[index + columnCount] + 1) }
                if col + 1 < columnCount, row + 1 < rowCount {
                    value = min(value, distances[index + columnCount + 1] + diagonal)
                }
                if col > 0, row + 1 < rowCount {
                    value = min(value, distances[index + columnCount - 1] + diagonal)
                }
                distances[index] = value
            }
        }

        self.cell = step
        self.cols = columnCount
        self.rows = rowCount
        self.inside = inside
        self.clearance = distances.map { $0.isFinite ? $0 * step : 0 }
    }

    /// Габариты набора контуров.
    static func bounds(of contours: [[Vec2]]) -> Rect2? {
        var minimum = Vec2(x: .infinity, y: .infinity)
        var maximum = Vec2(x: -.infinity, y: -.infinity)
        for contour in contours {
            for point in contour {
                minimum.x = min(minimum.x, point.x)
                minimum.y = min(minimum.y, point.y)
                maximum.x = max(maximum.x, point.x)
                maximum.y = max(maximum.y, point.y)
            }
        }
        guard minimum.x <= maximum.x, minimum.y <= maximum.y else { return nil }
        return Rect2(min: minimum, max: maximum)
    }

    /// Отрезки границы области.
    static func edges(of contours: [[Vec2]]) -> [(Vec2, Vec2)] {
        var edges: [(Vec2, Vec2)] = []
        for contour in contours where contour.count >= 3 {
            for index in contour.indices {
                edges.append((contour[index], contour[(index + 1) % contour.count]))
            }
        }
        return edges
    }

    /// Расстояние от точки до ближайшего отрезка границы.
    static func distance(to edges: [(Vec2, Vec2)], from point: Vec2) -> Double {
        var best = Double.infinity
        for edge in edges {
            let dx = edge.1.x - edge.0.x
            let dy = edge.1.y - edge.0.y
            let lengthSquared = dx * dx + dy * dy
            var t = 0.0
            if lengthSquared > 0 {
                t = ((point.x - edge.0.x) * dx + (point.y - edge.0.y) * dy) / lengthSquared
                t = min(1, max(0, t))
            }
            let closest = Vec2(x: edge.0.x + t * dx, y: edge.0.y + t * dy)
            let deltaX = point.x - closest.x
            let deltaY = point.y - closest.y
            let distance = (deltaX * deltaX + deltaY * deltaY).squareRoot()
            if distance < best { best = distance }
        }
        return best
    }
}
