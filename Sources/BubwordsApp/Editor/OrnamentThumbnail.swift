import SwiftUI
import BubwordsCore

/// Миниатюра орнамента: его контуры, нарисованные как фигура.
struct OrnamentThumbnail: View {

    /// Форма орнамента (nil — орнамента нет).
    let shape: OrnamentShape?

    var body: some View {
        Canvas { context, size in
            guard let shape, !shape.contours.isEmpty else { return }

            let bounds = shape.bounds
            let width = max(bounds.width, 0.001)
            let height = max(bounds.height, 0.001)
            let scale = min(size.width / width, size.height / height)
            let offsetX = (size.width - width * scale) / 2
            let offsetY = (size.height - height * scale) / 2

            func point(_ vector: Vec2) -> CGPoint {
                CGPoint(
                    x: offsetX + (vector.x - bounds.min.x) * scale,
                    y: size.height - offsetY - (vector.y - bounds.min.y) * scale
                )
            }

            // Дырки орнамента (например, у кольца) вырезаются правилом
            // нечётности, поэтому контуры собираются в один путь.
            var path = Path()
            for contour in shape.contours where contour.count >= 2 {
                path.move(to: point(contour[0]))
                for vertex in contour.dropFirst() {
                    path.addLine(to: point(vertex))
                }
                path.closeSubpath()
            }
            context.fill(path, with: .color(Color.orange), style: FillStyle(eoFill: true))
        }
        .background(Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
