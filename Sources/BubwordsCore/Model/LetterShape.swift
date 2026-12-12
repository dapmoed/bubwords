import Foundation

/// Параметры тела буквы (в миллиметрах).
///
/// Тип живёт в `BubwordsCore`, потому что на него ссылается модель проекта
/// (`Project`), а `BubwordsCore` не может зависеть от `BubwordsGeometry`.
/// В `BubwordsGeometry` объявлен одноимённый `typealias`, поэтому публичное
/// имя `BubwordsGeometry.LetterShape` продолжает работать.
public struct LetterShape: Sendable, Equatable, Codable {
    /// Высота заглавных.
    public var capHeightMM: Double
    /// Толщина выдавливания (высота тела по Z).
    public var thicknessMM: Double
    /// Радиус скругления верхней кромки.
    public var roundnessMM: Double
    /// Нижний фасок (в этой задаче не поддерживается, должно быть 0).
    public var bottomChamferMM: Double

    public init(
        capHeightMM: Double = 70,
        thicknessMM: Double = 22,
        roundnessMM: Double = 8,
        bottomChamferMM: Double = 0
    ) {
        self.capHeightMM = capHeightMM
        self.thicknessMM = thicknessMM
        self.roundnessMM = roundnessMM
        self.bottomChamferMM = bottomChamferMM
    }
}
