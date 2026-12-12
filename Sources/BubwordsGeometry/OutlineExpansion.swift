import Foundation
import BubwordsCore
import Manifold3D

/// Контур глифа, раздутый на заданное расстояние.
///
/// Раздувание делает букву массивнее, а концы штрихов — круглее: контур
/// смещается наружу по нормали, скругления в углах круглые. Ровно так же
/// расширяется тело буквы (см. `makeLetterBody`), поэтому вид сверху и
/// готовая модель совпадают.
public func expandedOutline(
    _ outline: GlyphOutline,
    by amountMM: Double
) throws -> GlyphOutline {
    guard amountMM > 0.01 else { return outline }

    let section = try letterSection(outline)
    guard !section.isEmpty else { throw GeometryError.emptyOutline }

    let expanded = section.offset(amount: amountMM)
    let contours: [[Vec2]] = expanded.polygons().map { polygon in
        polygon.vertices.map { vertex in
            Vec2(x: Double(vertex.x), y: Double(vertex.y))
        }
    }
    .filter { $0.count >= 3 }

    guard !contours.isEmpty else { throw GeometryError.emptyOutline }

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

    return GlyphOutline(contours: contours, bounds: Rect2(min: minimum, max: maximum))
}
