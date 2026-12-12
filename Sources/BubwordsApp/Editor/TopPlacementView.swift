import SwiftUI
import BubwordsCore

/// Вид сверху: буквы слова и расстановка орнаментов на них.
///
/// Рисует контуры букв (заливка `evenOdd`, поэтому дырки видны) и следы
/// орнаментов. Жесты: перетаскивание орнамента, масштабирование щипком,
/// поворот двумя пальцами, выбор буквы касанием.
struct TopPlacementView: View {

    /// Модель редактора.
    @Bindable var model: EditorModel

    /// Индекс буквы, которую сейчас тянут.
    @State private var draggedLetter: Int?

    /// Последнее применённое смещение перетаскивания, мм.
    @State private var appliedOffset = Vec2(x: 0, y: 0)

    /// Размер орнамента в начале щипка, мм.
    @State private var baseSize: Double?

    /// Поворот орнамента в начале жеста поворота, градусы.
    @State private var baseRotation: Double?

    /// Уже применённый поворот жеста, градусы.
    @State private var appliedRotation: Double = 0

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                draw(context: context, size: size)
            }
            .background(Color.primary.opacity(0.04))
            .contentShape(Rectangle())
            .gesture(
                dragGesture(in: proxy.size)
                    .simultaneously(with: magnifyGesture)
                    .simultaneously(with: rotateGesture)
            )
            .onTapGesture { location in
                select(at: location, in: proxy.size)
            }
            .overlay(alignment: .bottomLeading) {
                hint
            }
        }
    }

    /// Подсказка по управлению.
    private var hint: some View {
        Text("Тяните орнамент, щипок — размер, два пальца — поворот. Касание — выбор буквы.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(8)
    }

    // MARK: - Рисование

    /// Рисует слово и орнаменты.
    private func draw(context: GraphicsContext, size: CGSize) {
        let scene = scene()
        guard !scene.letters.isEmpty else { return }

        let transform = Transform(scene: scene, size: size)

        // Буквы.
        for letter in scene.letters {
            let path = path(for: letter.outline.contours, origin: letter.origin, transform: transform)
            guard !path.isEmpty else { continue }

            let isSelected = model.selectedLetterIndex == letter.index
            context.fill(
                path,
                with: .color(isSelected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.35)),
                style: FillStyle(eoFill: true)
            )
            if isSelected {
                context.stroke(path, with: .color(Color.accentColor), lineWidth: 1.5)
            }
        }

        // Орнаменты.
        for ornament in scene.ornaments {
            let path = path(for: ornament.shape.contours, origin: Vec2(x: 0, y: 0), transform: transform)
            guard !path.isEmpty else { continue }

            context.fill(path, with: .color(Color.orange), style: FillStyle(eoFill: true))
            if model.selectedLetterIndex == ornament.index {
                context.stroke(path, with: .color(Color.accentColor), lineWidth: 1.5)
            }
        }
    }

    /// Собирает путь из контуров.
    private func path(
        for contours: [[Vec2]],
        origin: Vec2,
        transform: Transform
    ) -> Path {
        var path = Path()
        for contour in contours where contour.count >= 2 {
            guard let first = contour.first else { continue }
            path.move(to: transform.point(Vec2(x: first.x + origin.x, y: first.y + origin.y)))
            for vertex in contour.dropFirst() {
                path.addLine(to: transform.point(Vec2(x: vertex.x + origin.x, y: vertex.y + origin.y)))
            }
            path.closeSubpath()
        }
        return path
    }

    // MARK: - Сцена

    /// Буквы и орнаменты слова в системе координат текста, мм.
    private func scene() -> Scene {
        var letters: [Scene.Letter] = []
        var ornaments: [Scene.Ornament] = []

        for (index, outline) in model.letterOutlines.sorted(by: { $0.key < $1.key }) {
            guard let origin = model.letterOrigins[index] else { continue }
            letters.append(Scene.Letter(index: index, outline: outline, origin: origin))

            guard let identifier = model.project.ornamentIDs[index] else { continue }
            guard let shape = try? model.ornamentLibrary.shape(id: identifier) else { continue }
            guard let placement = model.placement(for: index) else { continue }

            // Центр орнамента в системе координат текста: центр габаритов
            // буквы плюс смещение `placement.center`.
            let center = Vec2(
                x: origin.x + outline.bounds.center.x + placement.center.x,
                y: origin.y + outline.bounds.center.y + placement.center.y
            )
            let placed = transformed(
                shape,
                sizeMM: placement.sizeMM,
                rotationDegrees: placement.rotationDegrees,
                mirrored: placement.mirrored,
                center: center
            )
            ornaments.append(Scene.Ornament(index: index, shape: placed))
        }

        return Scene(letters: letters, ornaments: ornaments)
    }

    // MARK: - Жесты

    /// Перетаскивание орнамента.
    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let transform = Transform(scene: scene(), size: size)

                if draggedLetter == nil {
                    guard let hit = hit(at: value.startLocation, transform: transform) else { return }
                    model.selectedLetterIndex = hit.letterIndex
                    guard hit.isOrnament else { return }
                    draggedLetter = hit.letterIndex
                    appliedOffset = Vec2(x: 0, y: 0)
                    model.beginLiveEdit()
                    return
                }

                guard let index = draggedLetter else { return }

                let delta = Vec2(
                    x: Double(value.translation.width) - appliedOffset.x,
                    y: Double(-value.translation.height) - appliedOffset.y
                )
                appliedOffset = Vec2(
                    x: Double(value.translation.width),
                    y: Double(value.translation.height)
                )
                model.moveOrnament(letterIndex: index, by: delta)
            }
            .onEnded { _ in
                draggedLetter = nil
                appliedOffset = Vec2(x: 0, y: 0)
                model.endLiveEdit()
            }
    }

    /// Масштабирование щипком: меняет размер орнамента выбранной буквы.
    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard let index = model.selectedLetterIndex,
                      let placement = model.placement(for: index) else { return }
                if baseSize == nil {
                    baseSize = placement.sizeMM
                    model.beginLiveEdit()
                }
                guard let base = baseSize else { return }
                model.resizeOrnament(letterIndex: index, to: base * Double(value.magnification))
            }
            .onEnded { _ in
                baseSize = nil
                model.endLiveEdit()
            }
    }

    /// Поворот двумя пальцами: поворачивает орнамент выбранной буквы.
    private var rotateGesture: some Gesture {
        RotationGesture()
            .onChanged { value in
                guard let index = model.selectedLetterIndex,
                      let placement = model.placement(for: index) else { return }
                if baseRotation == nil {
                    baseRotation = placement.rotationDegrees
                    appliedRotation = 0
                    model.beginLiveEdit()
                }
                let delta = value.degrees - appliedRotation
                appliedRotation = value.degrees
                model.rotateOrnament(letterIndex: index, by: delta)
            }
            .onEnded { _ in
                baseRotation = nil
                appliedRotation = 0
                model.endLiveEdit()
            }
    }

    /// Выбирает букву под точкой касания.
    private func select(at location: CGPoint, in size: CGSize) {
        let transform = Transform(scene: scene(), size: size)
        guard let hit = hit(at: location, transform: transform) else { return }
        model.selectedLetterIndex = hit.letterIndex
    }

    /// Что находится под точкой экрана: буква или её орнамент.
    private func hit(at location: CGPoint, transform: Transform) -> Hit? {
        let point = transform.world(location)

        for ornament in scene().ornaments {
            if contains(point, bounds: ornament.shape.bounds) {
                return Hit(letterIndex: ornament.index, isOrnament: true)
            }
        }

        for letter in scene().letters {
            let bounds = letter.outline.bounds
            let shifted = Rect2(
                min: Vec2(x: bounds.min.x + letter.origin.x, y: bounds.min.y + letter.origin.y),
                max: Vec2(x: bounds.max.x + letter.origin.x, y: bounds.max.y + letter.origin.y)
            )
            if contains(point, bounds: shifted) {
                return Hit(letterIndex: letter.index, isOrnament: false)
            }
        }

        return nil
    }

    /// Точка внутри прямоугольника.
    private func contains(_ point: Vec2, bounds: Rect2) -> Bool {
        point.x >= bounds.min.x && point.x <= bounds.max.x
            && point.y >= bounds.min.y && point.y <= bounds.max.y
    }

    // MARK: - Вспомогательные типы

    /// Что нажали.
    private struct Hit {
        let letterIndex: Int
        let isOrnament: Bool
    }

    /// Сцена вида сверху.
    private struct Scene {

        /// Буква слова.
        struct Letter {
            let index: Int
            let outline: GlyphOutline
            let origin: Vec2
        }

        /// Орнамент на букве.
        struct Ornament {
            let index: Int
            let shape: OrnamentShape
        }

        let letters: [Letter]
        let ornaments: [Ornament]

        /// Габариты сцены в системе координат текста, мм.
        var bounds: Rect2 {
            var minimum = Vec2(x: .infinity, y: .infinity)
            var maximum = Vec2(x: -.infinity, y: -.infinity)

            for letter in letters {
                minimum.x = min(minimum.x, letter.outline.bounds.min.x + letter.origin.x)
                minimum.y = min(minimum.y, letter.outline.bounds.min.y + letter.origin.y)
                maximum.x = max(maximum.x, letter.outline.bounds.max.x + letter.origin.x)
                maximum.y = max(maximum.y, letter.outline.bounds.max.y + letter.origin.y)
            }

            guard minimum.x <= maximum.x, minimum.y <= maximum.y else {
                return Rect2(min: Vec2(x: 0, y: 0), max: Vec2(x: 1, y: 1))
            }
            return Rect2(min: minimum, max: maximum)
        }
    }

    /// Перевод миллиметров сцены в точки экрана.
    private struct Transform {

        /// Точек на миллиметр.
        let scale: CGFloat

        /// Смещение сцены на экране, точки.
        let offset: CGPoint

        /// Размер области рисования, точки.
        let size: CGSize

        init(scene: Scene, size: CGSize) {
            let bounds = scene.bounds
            let width = max(bounds.width, 0.001)
            let height = max(bounds.height, 0.001)

            let usableWidth = max(size.width - 40, 1)
            let usableHeight = max(size.height - 40, 1)
            let scale = min(usableWidth / CGFloat(width), usableHeight / CGFloat(height))

            self.scale = scale
            self.size = size
            self.offset = CGPoint(
                x: (size.width - CGFloat(width) * scale) / 2 - CGFloat(bounds.min.x) * scale,
                y: (size.height - CGFloat(height) * scale) / 2 - CGFloat(bounds.min.y) * scale
            )
        }

        /// Точка сцены в миллиметрах → точка экрана.
        func point(_ value: Vec2) -> CGPoint {
            CGPoint(
                x: offset.x + CGFloat(value.x) * scale,
                y: size.height - offset.y - CGFloat(value.y) * scale
            )
        }

        /// Точка экрана → точка сцены в миллиметрах.
        func world(_ point: CGPoint) -> Vec2 {
            Vec2(
                x: Double((point.x - offset.x) / scale),
                y: Double((size.height - point.y - offset.y) / scale)
            )
        }
    }
}
