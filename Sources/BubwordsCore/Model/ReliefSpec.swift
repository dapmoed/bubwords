import Foundation

/// Размещение орнамента на букве.
public struct OrnamentPlacement: Sendable, Equatable, Codable {
    /// Смещение центра орнамента относительно центра габаритов буквы, мм.
    public var center: Vec2
    /// Больший габарит орнамента после масштабирования, мм.
    public var sizeMM: Double
    /// Поворот орнамента против часовой стрелки, градусы.
    public var rotationDegrees: Double = 0
    /// Зеркалить орнамент относительно оси Y.
    public var mirrored: Bool = false

    public init(
        center: Vec2,
        sizeMM: Double,
        rotationDegrees: Double = 0,
        mirrored: Bool = false
    ) {
        self.center = center
        self.sizeMM = sizeMM
        self.rotationDegrees = rotationDegrees
        self.mirrored = mirrored
    }
}

/// Параметры рельефа на букве.
///
/// Тип живёт в `BubwordsCore` (см. `LetterShape`): на него ссылается модель
/// проекта. В `BubwordsGeometry` объявлен одноимённый `typealias`.
public struct ReliefSpec: Sendable, Equatable, Codable {
    /// Тип рельефа.
    public enum Mode: String, Codable, Sendable {
        /// Выпуклый рельеф — орнамент выступает вверх.
        case emboss
        /// Вдавленный рельеф — орнамент уходит в тело буквы.
        case deboss
    }

    /// Тип рельефа.
    public var mode: Mode = .emboss
    /// Глубина рельефа, мм.
    public var depthMM: Double = 2.5
    /// Ширина смягчения краёв рельефа, мм.
    public var softnessMM: Double = 1.0
    /// Отступ орнамента от края буквы, мм.
    public var edgeMarginMM: Double = 3.0

    public init(
        mode: Mode = .emboss,
        depthMM: Double = 2.5,
        softnessMM: Double = 1.0,
        edgeMarginMM: Double = 3.0
    ) {
        self.mode = mode
        self.depthMM = depthMM
        self.softnessMM = softnessMM
        self.edgeMarginMM = edgeMarginMM
    }
}
