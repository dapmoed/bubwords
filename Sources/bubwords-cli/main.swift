import Foundation
import BubwordsCore
import BubwordsGeometry

// MARK: - Разбор аргументов

/// Ошибка разбора командной строки.
struct UsageError: Error {
    let message: String
}

/// Разобранные параметры подкоманды `letter`.
struct LetterOptions {
    var character: Character = "B"
    var fontName: String = "ArialRoundedMTBold"
    var heightMM: Double = 70
    var thicknessMM: Double = 22
    var roundnessMM: Double = 8
    var output: URL = URL(fileURLWithPath: "out/letter.stl")
}

let usage = """
Использование:
  bubwords-cli letter <символ> --font <имя> --height <мм> --thickness <мм> --roundness <мм> --out <путь.stl>

Параметры:
  <символ>        символ буквы (например B или Б)
  --font          PostScript-имя шрифта (по умолчанию ArialRoundedMTBold)
  --height        высота заглавных, мм (по умолчанию 70)
  --thickness     толщина тела, мм (по умолчанию 22)
  --roundness     радиус скругления верхней кромки, мм (по умолчанию 8)
  --out           путь к файлу STL (по умолчанию out/letter.stl)
"""

/// Разбирает аргументы подкоманды `letter`.
func parseLetterOptions(_ arguments: [String]) throws -> LetterOptions {
    var options = LetterOptions()
    var index = 0

    if let first = arguments.first, !first.hasPrefix("--") {
        guard first.count == 1, let character = first.first else {
            throw UsageError(message: "Символ «\(first)» должен состоять из одного знака.")
        }
        options.character = character
        index = 1
    }

    while index < arguments.count {
        let argument = arguments[index]
        guard argument.hasPrefix("--") else {
            throw UsageError(message: "Неизвестный аргумент «\(argument)».")
        }

        func value() throws -> String {
            let next = index + 1
            guard next < arguments.count else {
                throw UsageError(message: "Аргументу «\(argument)» нужно значение.")
            }
            index = next
            return arguments[next]
        }

        switch argument {
        case "--font":
            options.fontName = try value()
        case "--height":
            options.heightMM = try number(for: argument, value: try value())
        case "--thickness":
            options.thicknessMM = try number(for: argument, value: try value())
        case "--roundness":
            options.roundnessMM = try number(for: argument, value: try value())
        case "--out":
            options.output = URL(fileURLWithPath: try value())
        default:
            throw UsageError(message: "Неизвестный аргумент «\(argument)».")
        }
        index += 1
    }

    return options
}

/// Разбирает число из строки.
func number(for argument: String, value: String) throws -> Double {
    guard let number = Double(value) else {
        throw UsageError(message: "Аргумент «\(argument)» требует число, получено «\(value)».")
    }
    return number
}

// MARK: - Подкоманда `letter`

/// Строит тело буквы и записывает его в STL.
func runLetter(_ arguments: [String]) throws {
    let options = try parseLetterOptions(arguments)

    let font = FontRef(postScriptName: options.fontName, fileURL: nil)
    let shaped = try shape(text: String(options.character), font: font, capHeightMM: options.heightMM)
    guard let glyph = shaped.first else {
        throw UsageError(message: "Символ «\(options.character)» не раскладывается.")
    }

    var outline = try glyphOutline(glyph: glyph.glyph, font: font, capHeightMM: options.heightMM)
    outline = translate(outline, by: glyph.origin)

    let shape = LetterShape(
        capHeightMM: options.heightMM,
        thicknessMM: options.thicknessMM,
        roundnessMM: options.roundnessMM
    )
    let mesh = try makeLetterBody(outline, shape: shape)

    let directory = options.output.deletingLastPathComponent()
    if !directory.path.isEmpty {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    try writeSTL(mesh, to: options.output)

    let stats = solidStats(mesh)
    print(String(
        format: "Готово: %@ — треугольников %d, вершин %d, объём %.1f мм³",
        options.output.path,
        stats.triangleCount,
        stats.vertexCount,
        stats.volumeMM3
    ))
    print(String(
        format: "Габариты: %.2f × %.2f × %.2f мм (z от %.2f до %.2f)",
        stats.bounds.max.x - stats.bounds.min.x,
        stats.bounds.max.y - stats.bounds.min.y,
        stats.bounds.max.z - stats.bounds.min.z,
        stats.bounds.min.z,
        stats.bounds.max.z
    ))
}

/// Смещает контур глифа вместе с его габаритами.
func translate(_ outline: GlyphOutline, by offset: Vec2) -> GlyphOutline {
    guard offset.x != 0 || offset.y != 0 else { return outline }
    let contours = outline.contours.map { contour in
        contour.map { Vec2(x: $0.x + offset.x, y: $0.y + offset.y) }
    }
    let bounds = Rect2(
        min: Vec2(x: outline.bounds.min.x + offset.x, y: outline.bounds.min.y + offset.y),
        max: Vec2(x: outline.bounds.max.x + offset.x, y: outline.bounds.max.y + offset.y)
    )
    return GlyphOutline(contours: contours, bounds: bounds)
}

// MARK: - Точка входа

let arguments = Array(CommandLine.arguments.dropFirst())

do {
    guard let command = arguments.first else {
        throw UsageError(message: "Не указана подкоманда.")
    }
    switch command {
    case "letter":
        try runLetter(Array(arguments.dropFirst()))
    case "--help", "-h", "help":
        print(usage)
    default:
        throw UsageError(message: "Неизвестная подкоманда «\(command)».")
    }
} catch let error as UsageError {
    FileHandle.standardError.write(Data("Ошибка: \(error.message)\n\n".utf8))
    FileHandle.standardError.write(Data(usage.utf8))
    exit(1)
} catch let error as FontError {
    switch error {
    case .fontNotFound(let name):
        FileHandle.standardError.write(Data("Ошибка: шрифт «\(name)» не найден.\n".utf8))
    case .glyphUnavailable(let character):
        FileHandle.standardError.write(Data("Ошибка: в шрифте нет символа «\(character)».\n".utf8))
    }
    exit(1)
} catch let error as GeometryError {
    switch error {
    case .emptyOutline:
        FileHandle.standardError.write(Data("Ошибка: контур символа пуст.\n".utf8))
    case .notManifold:
        FileHandle.standardError.write(Data("Ошибка: построенное тело не замкнуто (не Manifold).\n".utf8))
    case .invalidParameters(let reason):
        FileHandle.standardError.write(Data("Ошибка: неверные параметры — \(reason).\n".utf8))
    }
    exit(1)
} catch {
    FileHandle.standardError.write(Data("Ошибка: \(error)\n".utf8))
    exit(1)
}
