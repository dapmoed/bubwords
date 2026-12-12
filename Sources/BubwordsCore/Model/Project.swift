import Foundation

/// Стол 3D-принтера: рабочая область в миллиметрах.
///
/// Начало координат — центр стола, Z вверх, z = 0 — плоскость стола.
public struct Plate: Sendable, Equatable, Codable {
    /// Ширина стола, мм.
    public var widthMM: Double = 256
    /// Глубина стола, мм.
    public var depthMM: Double = 256
    /// Высота стола, мм.
    public var heightMM: Double = 256

    public init(
        widthMM: Double = 256,
        depthMM: Double = 256,
        heightMM: Double = 256
    ) {
        self.widthMM = widthMM
        self.depthMM = depthMM
        self.heightMM = heightMM
    }

    /// Стол Bambu Lab P1S (256 × 256 × 256 мм).
    public static let bambuP1S = Plate()
}

/// Модель проекта: текст, шрифт, форма букв и орнаменты по буквам.
public struct Project: Sendable, Equatable, Codable {
    /// Текст слова.
    public var text: String
    /// Шрифт.
    public var font: FontRef
    /// Параметры тела буквы.
    public var shape: LetterShape
    /// Дополнительный интервал между соседними буквами, мм.
    public var letterSpacingMM: Double = 0
    /// Параметры рельефа.
    public var relief: ReliefSpec = .init()
    /// Положение орнамента на букве: ключ — индекс буквы в исходном тексте.
    public var ornaments: [Int: OrnamentPlacement] = [:]
    /// Идентификатор орнамента на букве: ключ — индекс буквы в исходном тексте.
    ///
    /// Идентификатор — либо элемент библиотеки орнаментов, либо путь к файлу.
    public var ornamentIDs: [Int: String] = [:]
    /// Вписать слово в стол с полями по 10 мм.
    public var fitToPlate: Bool = false

    public init(
        text: String,
        font: FontRef,
        shape: LetterShape = LetterShape(),
        letterSpacingMM: Double = 0,
        relief: ReliefSpec = ReliefSpec(),
        ornaments: [Int: OrnamentPlacement] = [:],
        ornamentIDs: [Int: String] = [:],
        fitToPlate: Bool = false
    ) {
        self.text = text
        self.font = font
        self.shape = shape
        self.letterSpacingMM = letterSpacingMM
        self.relief = relief
        self.ornaments = ornaments
        self.ornamentIDs = ornamentIDs
        self.fitToPlate = fitToPlate
    }
}
