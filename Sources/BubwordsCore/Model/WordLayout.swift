import Foundation
import CoreText

/// Ошибки раскладки слова.
public enum LayoutError: Error, Equatable {
    /// В тексте нет ни одной буквы — раскладывать нечего.
    case emptyText
    /// Параметры раскладки недопустимы.
    case invalidParameters(String)
}

/// Глиф раскладки вместе с индексом символа в исходном тексте.
public struct IndexedGlyph: Sendable, Equatable {
    /// Индекс символа в исходном тексте (пробелы учитываются).
    public let index: Int
    /// Символ.
    public let character: Character
    /// Глиф шрифта.
    public let glyph: CGGlyph
    /// Позиция начала глифа в строке, мм.
    public let origin: Vec2

    public init(index: Int, character: Character, glyph: CGGlyph, origin: Vec2) {
        self.index = index
        self.character = character
        self.glyph = glyph
        self.origin = origin
    }
}

/// Раскладывает текст и сопоставляет каждый глиф с его индексом в тексте.
///
/// Индексы — в исходной строке, поэтому пробелы не «съедают» номера:
/// для «А Б» это будут 0, 1 и 2.
public func shapedGlyphs(
    text: String,
    font: FontRef,
    capHeightMM: Double,
    letterSpacingMM: Double = 0
) throws -> [IndexedGlyph] {
    let shaped = try shape(
        text: text,
        font: font,
        capHeightMM: capHeightMM,
        letterSpacingMM: letterSpacingMM
    )
    let characters = Array(text)

    var result: [IndexedGlyph] = []
    var cursor = 0
    for item in shaped {
        // Глифы идут в том же порядке, что и символы текста: ищем следующее
        // совпадение, чтобы восстановить индекс в исходной строке.
        var index = cursor
        while index < characters.count, characters[index] != item.character {
            index += 1
        }
        if index >= characters.count { index = cursor }
        cursor = index + 1
        result.append(
            IndexedGlyph(
                index: index,
                character: item.character,
                glyph: item.glyph,
                origin: item.origin
            )
        )
    }

    return result
}

/// Положение буквы на столе.
public struct LetterPlacement: Sendable, Equatable {
    /// Индекс буквы в исходном тексте (пробелы пропускаются, индексы не сдвигаются).
    public let index: Int
    /// Символ буквы.
    public let character: Character
    /// Начало глифа на столе, мм.
    public let origin: Vec2
    /// Габариты буквы на столе, мм.
    public let bounds: Rect2

    public init(index: Int, character: Character, origin: Vec2, bounds: Rect2) {
        self.index = index
        self.character = character
        self.origin = origin
        self.bounds = bounds
    }
}

/// Раскладка слова на столе.
public struct WordLayout: Sendable, Equatable {
    /// Буквы слова по порядку.
    public let letters: [LetterPlacement]
    /// Габариты всего слова на столе, мм.
    public let bounds: Rect2
    /// Коэффициент масштабирования (1 — без масштабирования).
    public let scale: Double

    public init(letters: [LetterPlacement], bounds: Rect2, scale: Double) {
        self.letters = letters
        self.bounds = bounds
        self.scale = scale
    }
}

/// Поле от края стола при вписывании слова, мм.
public let plateMarginMM: Double = 10

/// Раскладывает слово на столе: центрирует и при необходимости вписывает в стол.
///
/// Пробелы не дают букв, но учитываются в нумерации: для «А Б» это будут
/// буквы с индексами 0 и 2. Кернинг шрифта сохраняется — позиции букв
/// берутся из раскладки CoreText.
///
/// - Parameters:
///   - project: модель слова;
///   - plate: стол принтера (по умолчанию — Bambu Lab P1S);
///   - bodyMarginMM: запас от края стола под выступ тел букв за контуры
///     глифов, мм. Тела букв шире контуров, поэтому без этого запаса слово
///     выходит за стол.
/// - Throws: `LayoutError.emptyText`, если в тексте нет букв.
public func layoutWord(
    _ project: Project,
    plate: Plate = .bambuP1S,
    bodyMarginMM: Double = 0
) throws -> WordLayout {
    let glyphs = try shapedGlyphs(
        text: project.text,
        font: project.font,
        capHeightMM: project.shape.capHeightMM,
        letterSpacingMM: project.letterSpacingMM
    )

    // Габариты букв в системе координат текста (начало строки, базовая линия).
    var entries: [(index: Int, character: Character, origin: Vec2, bounds: Rect2)] = []
    for item in glyphs {
        guard !item.character.isWhitespace else { continue }
        let outline = try glyphOutline(
            glyph: item.glyph,
            font: project.font,
            capHeightMM: project.shape.capHeightMM
        )
        entries.append(
            (
                index: item.index,
                character: item.character,
                origin: item.origin,
                bounds: offset(outline.bounds, by: item.origin)
            )
        )
    }

    guard !entries.isEmpty else { throw LayoutError.emptyText }

    var minimum = entries[0].bounds.min
    var maximum = entries[0].bounds.max
    for entry in entries.dropFirst() {
        minimum.x = min(minimum.x, entry.bounds.min.x)
        minimum.y = min(minimum.y, entry.bounds.min.y)
        maximum.x = max(maximum.x, entry.bounds.max.x)
        maximum.y = max(maximum.y, entry.bounds.max.y)
    }

    let width = maximum.x - minimum.x
    let height = maximum.y - minimum.y

    // Масштаб: только в меньшую сторону, чтобы вписать слово в стол с полями.
    // `bodyMarginMM` — запас под выступ тел букв за контуры глифов («надутость»):
    // тела шире контуров, поэтому слово вписывается по телам, а не по глифам.
    var scale = 1.0
    if project.fitToPlate {
        let margin = plateMarginMM + max(0, bodyMarginMM)
        let usableWidth = plate.widthMM - 2 * margin
        let usableDepth = plate.depthMM - 2 * margin
        if width > usableWidth, width > 0 {
            scale = min(scale, usableWidth / width)
        }
        if height > usableDepth, height > 0 {
            scale = min(scale, usableDepth / height)
        }
    }

    // Центрирование: середина габаритов слова — в начале координат стола.
    let scaledMinimum = Vec2(x: minimum.x * scale, y: minimum.y * scale)
    let scaledMaximum = Vec2(x: maximum.x * scale, y: maximum.y * scale)
    let offset = Vec2(
        x: -(scaledMinimum.x + scaledMaximum.x) / 2,
        y: -(scaledMinimum.y + scaledMaximum.y) / 2
    )

    let letters: [LetterPlacement] = entries.map { entry in
        LetterPlacement(
            index: entry.index,
            character: entry.character,
            origin: Vec2(
                x: entry.origin.x * scale + offset.x,
                y: entry.origin.y * scale + offset.y
            ),
            bounds: Rect2(
                min: Vec2(
                    x: entry.bounds.min.x * scale + offset.x,
                    y: entry.bounds.min.y * scale + offset.y
                ),
                max: Vec2(
                    x: entry.bounds.max.x * scale + offset.x,
                    y: entry.bounds.max.y * scale + offset.y
                )
            )
        )
    }

    let bounds = Rect2(
        min: Vec2(x: scaledMinimum.x + offset.x, y: scaledMinimum.y + offset.y),
        max: Vec2(x: scaledMaximum.x + offset.x, y: scaledMaximum.y + offset.y)
    )

    return WordLayout(letters: letters, bounds: bounds, scale: scale)
}

/// Смещает прямоугольник на вектор.
private func offset(_ rect: Rect2, by delta: Vec2) -> Rect2 {
    Rect2(
        min: Vec2(x: rect.min.x + delta.x, y: rect.min.y + delta.y),
        max: Vec2(x: rect.max.x + delta.x, y: rect.max.y + delta.y)
    )
}
