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
    /// Полнота купола буквы.
    ///
    /// Раньше параметр задавал радиус скругления верхней кромки; теперь он
    /// задаёт форму купола: 0 — острая «палатка», 8 — круглая дуга, больше —
    /// ещё полнее и круглее. Плоской верхней площадки у буквы нет вовсе.
    public var roundnessMM: Double
    /// Расширение штриха буквы, мм.
    ///
    /// Контур глифа раздувается на это расстояние: буква становится массивнее,
    /// а концы штрихов — круглее. Ноль — исходный контур шрифта.
    public var strokeExpansionMM: Double
    /// Нижний фасок (в этой задаче не поддерживается, должно быть 0).
    public var bottomChamferMM: Double

    public init(
        capHeightMM: Double = 70,
        thicknessMM: Double = 22,
        roundnessMM: Double = 8,
        strokeExpansionMM: Double = 0,
        bottomChamferMM: Double = 0
    ) {
        self.capHeightMM = capHeightMM
        self.thicknessMM = thicknessMM
        self.roundnessMM = roundnessMM
        self.strokeExpansionMM = strokeExpansionMM
        self.bottomChamferMM = bottomChamferMM
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        capHeightMM = try container.decode(Double.self, forKey: .capHeightMM)
        thicknessMM = try container.decode(Double.self, forKey: .thicknessMM)
        roundnessMM = try container.decode(Double.self, forKey: .roundnessMM)
        // Поле добавлено позже старых проектов: отсутствие — ноль.
        strokeExpansionMM = try container.decodeIfPresent(Double.self, forKey: .strokeExpansionMM) ?? 0
        bottomChamferMM = try container.decodeIfPresent(Double.self, forKey: .bottomChamferMM) ?? 0
    }
}
