import Foundation
import BubwordsCore

/// Поле штриха буквы на равномерной сетке.
///
/// Сечение штриха буквы — окружность, срезанная плоскостью стола (усечённый
/// круг). Чтобы построить такое сечение, нужны две величины:
///
/// - знаковое расстояние до контура глифа `distance` (положительное внутри
///   буквы): по нему определяется, насколько точка «вглубь» штриха;
/// - локальная полуширина штриха `halfWidth`: расстояние от медиальной оси
///   штриха до его края — это полуширина основания сечения.
///
/// Медиальная ось штриха — это гребень поля расстояния (его локальные
/// максимумы). Значение полуширины распространяется от гребня вниз по
/// градиенту поля: каждая точка берёт полуширину ближайшей точки, лежащей
/// выше по градиенту.
struct StrokeField {

    /// Координаты левого нижнего узла сетки, мм.
    let originX: Double
    let originY: Double
    /// Шаг сетки, мм.
    let spacing: Double
    /// Число узлов сетки по X и по Y.
    let columns: Int
    let rows: Int
    /// Знаковое расстояние до контура глифа: положительное внутри буквы, мм.
    let distance: [Double]
    /// Локальная полуширина штриха: расстояние от медиальной оси до края, мм.
    let halfWidth: [Double]

    // MARK: - Построение

    /// Строит поле штриха по контурам глифа.
    ///
    /// - Parameters:
    ///   - contours: контуры глифа;
    ///   - bounds: габариты глифа;
    ///   - margin: запас сетки за габариты глифа, мм. Запас должен покрывать
    ///     всю «надутость» штриха: тело выходит за контур глифа.
    ///   - spacing: шаг сетки, мм.
    static func build(
        contours: [[Vec2]],
        bounds: Rect2,
        margin: Double,
        spacing: Double
    ) -> StrokeField {
        let originX = bounds.min.x - margin
        let originY = bounds.min.y - margin
        let columns = max(2, Int((bounds.max.x + margin - originX) / spacing) + 1)
        let rows = max(2, Int((bounds.max.y + margin - originY) / spacing) + 1)
        let count = columns * rows

        // Знаковое расстояние до контура: положительное внутри буквы.
        let probe = ContourDistance(contours: contours, cell: probeCellMM, maxDistance: probeCellMM)
        var distance = [Double](repeating: 0, count: count)
        for j in 0..<rows {
            let y = originY + Double(j) * spacing
            for i in 0..<columns {
                let x = originX + Double(i) * spacing
                distance[j * columns + i] = probe.distance(x, y)
            }
        }

        // Градиент поля: направление наибольшего роста расстояния (внутрь
        // буквы) — по нему полуширина распространяется от медиальной оси.
        var gradientX = [Double](repeating: 0, count: count)
        var gradientY = [Double](repeating: 0, count: count)
        for j in 0..<rows {
            for i in 0..<columns {
                let left = distance[j * columns + max(i - 1, 0)]
                let right = distance[j * columns + min(i + 1, columns - 1)]
                let below = distance[max(j - 1, 0) * columns + i]
                let above = distance[min(j + 1, rows - 1) * columns + i]
                gradientX[j * columns + i] = (right - left) / (2 * spacing)
                gradientY[j * columns + i] = (above - below) / (2 * spacing)
            }
        }

        // Узлы обрабатываются в порядке убывания расстояния: узел, лежащий
        // выше по градиенту, к этому моменту уже посчитан.
        var order = [Int](0..<count)
        order.sort { distance[$0] > distance[$1] }

        var halfWidth = [Double](repeating: 0, count: count)
        for index in order {
            let column = index % columns
            let row = index / columns
            let gx = gradientX[index]
            let gy = gradientY[index]
            let magnitude = (gx * gx + gy * gy).squareRoot()

            var bestValue = -Double.infinity
            var bestIndex = -1
            for dRow in -1...1 {
                for dColumn in -1...1 {
                    if dColumn == 0 && dRow == 0 { continue }
                    let nextColumn = column + dColumn
                    let nextRow = row + dRow
                    guard nextColumn >= 0, nextColumn < columns,
                          nextRow >= 0, nextRow < rows else { continue }
                    if magnitude > gradientEpsilon {
                        let dot = Double(dColumn) * gx + Double(dRow) * gy
                        guard dot > 0 else { continue }
                    }
                    let candidate = nextRow * columns + nextColumn
                    if distance[candidate] > bestValue {
                        bestValue = distance[candidate]
                        bestIndex = candidate
                    }
                }
            }

            if bestIndex >= 0, bestValue > distance[index] + ridgeEpsilon {
                // Точка ниже медиальной оси: полуширину наследует от точки
                // выше по градиенту.
                halfWidth[index] = halfWidth[bestIndex]
            } else {
                // Медиальная ось: здесь полуширина равна расстоянию до края.
                halfWidth[index] = distance[index]
            }
        }

        // Медиальная ось штриха разветвляется там, где штрихи буквы смыкаются
        // (например, у ствола и «спинки» буквы Б). На разветвлении
        // полуширина меняется скачком, и изоповерхность тела рвётся: сглаживание
        // убирает обрыв.
        let smoothed = StrokeField.smooth(halfWidth, columns: columns, rows: rows, radius: 5)

        return StrokeField(
            originX: originX,
            originY: originY,
            spacing: spacing,
            columns: columns,
            rows: rows,
            distance: distance,
            halfWidth: smoothed
        )
    }

    /// Сглаживание поля по прямоугольному окну (два прохода: по X и по Y).
    ///
    /// Значения на краях сетки повторяются: поле не «оборачивается».
    static func smooth(
        _ values: [Double],
        columns: Int,
        rows: Int,
        radius: Int
    ) -> [Double] {
        guard radius > 0 else { return values }

        var horizontal = [Double](repeating: 0, count: values.count)
        for row in 0..<rows {
            for column in 0..<columns {
                var sum = 0.0
                for offset in -radius...radius {
                    let index = min(max(column + offset, 0), columns - 1)
                    sum += values[row * columns + index]
                }
                horizontal[row * columns + column] = sum / Double(2 * radius + 1)
            }
        }

        var result = [Double](repeating: 0, count: values.count)
        for column in 0..<columns {
            for row in 0..<rows {
                var sum = 0.0
                for offset in -radius...radius {
                    let index = min(max(row + offset, 0), rows - 1)
                    sum += horizontal[index * columns + column]
                }
                result[row * columns + column] = sum / Double(2 * radius + 1)
            }
        }
        return result
    }

    /// Размер ячейки поиска ближайшего отрезка контура, мм.
    ///
    /// Ячейка должна быть не меньше расстояния, на котором ещё нужна точность
    /// расстояния: иначе ближайший отрезок не попадёт в просматриваемые
    /// соседние ячейки и расстояние посчитается неверно.
    private static let probeCellMM = 48.0

    /// Порог, ниже которого градиент считается нулевым.
    private static let gradientEpsilon = 1e-9

    /// Порог различимости соседних узлов поля расстояния.
    private static let ridgeEpsilon = 1e-9

    // MARK: - Значения поля

    /// Значения поля в точке: знаковое расстояние и локальная полуширина.
    ///
    /// Значения интерполируются билинейно: поле считается на сетке мельче
    /// шага уровневого множества, поэтому огранка тела остаётся гладкой.
    func sample(_ x: Double, _ y: Double) -> (distance: Double, halfWidth: Double) {
        let fx = (x - originX) / spacing
        let fy = (y - originY) / spacing
        let column = min(max(Int(fx.rounded(.down)), 0), columns - 2)
        let row = min(max(Int(fy.rounded(.down)), 0), rows - 2)
        let tx = min(max(fx - Double(column), 0), 1)
        let ty = min(max(fy - Double(row), 0), 1)

        let lowerLeft = row * columns + column
        let lowerRight = lowerLeft + 1
        let upperLeft = (row + 1) * columns + column
        let upperRight = upperLeft + 1

        let distance = mix(
            mix(distance[lowerLeft], distance[lowerRight], tx),
            mix(distance[upperLeft], distance[upperRight], tx),
            ty
        )
        let halfWidth = mix(
            mix(halfWidth[lowerLeft], halfWidth[lowerRight], tx),
            mix(halfWidth[upperLeft], halfWidth[upperRight], tx),
            ty
        )
        return (distance, halfWidth)
    }

    /// Линейная интерполяция между двумя значениями.
    private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    /// Наибольшая полуширина штриха в поле, мм.
    var maxHalfWidth: Double {
        halfWidth.reduce(0) { max($0, $1) }
    }

    /// Наименьшая полуширина штриха в поле, мм.
    var minHalfWidth: Double {
        halfWidth.reduce(.infinity) { min($0, $1) }
    }
}
