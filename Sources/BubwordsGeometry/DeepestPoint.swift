import Foundation
import BubwordsCore

/// Самая «толстая» точка буквы.
///
/// Это точка внутри контура, удалённая от него дальше всего. Орнамент
/// кладётся именно на неё: в середине габаритов буквы может быть пустота
/// (например, окошко в «Б»), и рельеф там некуда наносить.
public func deepestPoint(in outline: GlyphOutline, stepMM: Double = 0.5) -> Vec2? {
    let distance = ContourDistance(contours: outline.contours)
    let bounds = outline.bounds
    let step = max(stepMM, 0.1)

    var best: (point: Vec2, distance: Double)?
    var y = bounds.min.y
    while y <= bounds.max.y {
        var x = bounds.min.x
        while x <= bounds.max.x {
            let value = distance.distance(x, y)
            if value > 0 {
                if best == nil || value > best!.distance {
                    best = (Vec2(x: x, y: y), value)
                }
            }
            x += step
        }
        y += step
    }

    return best?.point
}
