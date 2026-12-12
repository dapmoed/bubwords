import Foundation
import BubwordsCore
import BubwordsGeometry
import Manifold3D

// MARK: - Разбор аргументов

/// Ошибка разбора командной строки.
struct UsageError: Error {
    let message: String
}

/// Разобранные параметры подкоманды `letter`.
struct LetterOptions {
    var character: Character = "B"
    var fontName: String = BundledFonts.comfortaaBold
    var heightMM: Double = 70
    var thicknessMM: Double = 22
    var roundnessMM: Double = 8
    var expansionMM: Double = 0
    var output: URL = URL(fileURLWithPath: "out/letter.stl")
}

/// Разобранные параметры подкоманды `ornament`.
struct OrnamentOptions {
    var file: URL = URL(fileURLWithPath: "")
    var character: Character = "B"
    var fontName: String = BundledFonts.comfortaaBold
    var heightMM: Double = 70
    var thicknessMM: Double = 22
    var roundnessMM: Double = 8
    var expansionMM: Double = 0
    var sizeMM: Double = 24
    var depthMM: Double = 2.5
    var softnessMM: Double = 1.0
    var edgeMarginMM: Double = 3.0
    var mode: ReliefSpec.Mode = .emboss
    var offsetX: Double = 0
    var offsetY: Double = 0
    var output: URL = URL(fileURLWithPath: "out/ornament.stl")
}

/// Разобранные параметры подкоманды `word`.
struct WordOptions {
    var text: String = ""
    var fontName: String = BundledFonts.comfortaaBold
    var heightMM: Double = 70
    var thicknessMM: Double = 22
    var roundnessMM: Double = 8
    var expansionMM: Double = 0
    var letterSpacingMM: Double = 0
    var fitToPlate: Bool = false
    /// Орнаменты: индекс буквы в исходном тексте → идентификатор орнамента.
    var ornaments: [(index: Int, identifier: String)] = []
    var ornamentSizeMM: Double = 24
    var depthMM: Double = 2.5
    var softnessMM: Double = 1.0
    var edgeMarginMM: Double = 3.0
    var mode: ReliefSpec.Mode = .emboss
    var output: URL = URL(fileURLWithPath: "out/word.stl")
}

let usage = """
Использование:
  bubwords-cli letter <символ> --font <имя> --height <мм> --thickness <мм> --roundness <мм> --out <путь.stl>
  bubwords-cli ornament <файл.svg> --size <мм> --depth <мм> --mode emboss|deboss [остальные параметры]
  bubwords-cli word <текст> --ornament <индекс>=<файл.svg> [параметры] --out <путь.stl>

Параметры `letter`:
  <символ>        символ буквы (например B или Б)
  --font          PostScript-имя шрифта (по умолчанию Comfortaa-Bold)
  --height        высота заглавных, мм (по умолчанию 70)
  --thickness     толщина тела, мм (по умолчанию 22)
  --roundness     радиус скругления верхней кромки, мм (по умолчанию 8)
  --out           путь к файлу STL (по умолчанию out/letter.stl)

Параметры `ornament`:
  <файл.svg>      файл орнамента (SVG)
  --size          больший габарит орнамента, мм (по умолчанию 24)
  --depth         глубина рельефа, мм (по умолчанию 2,5)
  --mode          emboss (выпуклый) или deboss (вдавленный), по умолчанию emboss
  --softness      ширина смягчения краёв рельефа, мм (по умолчанию 1)
  --margin        отступ орнамента от края буквы, мм (по умолчанию 3)
  --x             смещение орнамента по X относительно центра буквы, мм
  --y             смещение орнамента по Y относительно центра буквы, мм
  --character     символ буквы (по умолчанию B)
  --font          PostScript-имя шрифта (по умолчанию Comfortaa-Bold)
  --height        высота заглавных, мм (по умолчанию 70)
  --thickness     толщина тела, мм (по умолчанию 22)
  --roundness     радиус скругления верхней кромки, мм (по умолчанию 8)
  --out           путь к файлу STL (по умолчанию out/ornament.stl)

Параметры `word`:
  <текст>         текст слова (в кавычках, если есть пробелы)
  --ornament      орнамент на букве: <индекс буквы>=<файл.svg или элемент библиотеки>
                  (ключ можно указать несколько раз)
  --font          PostScript-имя шрифта (по умолчанию Comfortaa-Bold)
  --height        высота заглавных, мм (по умолчанию 70)
  --thickness     толщина тела, мм (по умолчанию 22)
  --roundness     радиус скругления верхней кромки, мм (по умолчанию 8)
  --spacing       межбуквенный интервал, мм (по умолчанию 0)
  --fit           вписать слово в стол с полями по 10 мм
  --ornament-size больший габарит орнамента, мм (по умолчанию 24)
  --depth         глубина рельефа, мм (по умолчанию 2,5)
  --mode          emboss (выпуклый) или deboss (вдавленный), по умолчанию emboss
  --softness      ширина смягчения краёв рельефа, мм (по умолчанию 1)
  --margin        отступ орнамента от края буквы, мм (по умолчанию 3)
  --out           путь к файлу STL (по умолчанию out/word.stl)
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
        case "--expansion":
            options.expansionMM = try number(for: argument, value: try value())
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

/// Разбирает аргументы подкоманды `ornament`.
func parseOrnamentOptions(_ arguments: [String]) throws -> OrnamentOptions {
    var options = OrnamentOptions()
    var index = 0

    if let first = arguments.first, !first.hasPrefix("--") {
        options.file = URL(fileURLWithPath: first)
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
        case "--size":
            options.sizeMM = try number(for: argument, value: try value())
        case "--depth":
            options.depthMM = try number(for: argument, value: try value())
        case "--mode":
            let raw = try value()
            guard let mode = ReliefSpec.Mode(rawValue: raw) else {
                throw UsageError(message: "Режим «\(raw)» неизвестен: ожидается emboss или deboss.")
            }
            options.mode = mode
        case "--softness":
            options.softnessMM = try number(for: argument, value: try value())
        case "--margin":
            options.edgeMarginMM = try number(for: argument, value: try value())
        case "--x":
            options.offsetX = try number(for: argument, value: try value())
        case "--y":
            options.offsetY = try number(for: argument, value: try value())
        case "--character":
            let raw = try value()
            guard raw.count == 1, let character = raw.first else {
                throw UsageError(message: "Символ «\(raw)» должен состоять из одного знака.")
            }
            options.character = character
        case "--font":
            options.fontName = try value()
        case "--height":
            options.heightMM = try number(for: argument, value: try value())
        case "--thickness":
            options.thicknessMM = try number(for: argument, value: try value())
        case "--roundness":
            options.roundnessMM = try number(for: argument, value: try value())
        case "--expansion":
            options.expansionMM = try number(for: argument, value: try value())
        case "--out":
            options.output = URL(fileURLWithPath: try value())
        default:
            throw UsageError(message: "Неизвестный аргумент «\(argument)».")
        }
        index += 1
    }

    return options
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
        roundnessMM: options.roundnessMM,
        strokeExpansionMM: options.expansionMM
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

// MARK: - Подкоманда `ornament`

/// Строит букву с рельефом орнамента и записывает её в STL.
func runOrnament(_ arguments: [String]) throws {
    let options = try parseOrnamentOptions(arguments)
    guard !options.file.path.isEmpty else {
        throw UsageError(message: "Не указан файл орнамента.")
    }

    let data = try Data(contentsOf: options.file)
    let ornament = try traceOrnament(.svg(data))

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
        roundnessMM: options.roundnessMM,
        strokeExpansionMM: options.expansionMM
    )
    let body = try makeLetterBody(outline, shape: shape)

    let relief = ReliefSpec(
        mode: options.mode,
        depthMM: options.depthMM,
        softnessMM: options.softnessMM,
        edgeMarginMM: options.edgeMarginMM
    )
    let placement = OrnamentPlacement(
        center: Vec2(x: options.offsetX, y: options.offsetY),
        sizeMM: options.sizeMM
    )

    let footprint = try ornamentFootprint(
        outline: outline,
        ornament: ornament,
        placement: placement,
        relief: relief,
        expansionMM: options.expansionMM
    )
    let mesh = try applyRelief(
        body: body,
        footprint: footprint,
        thicknessMM: options.thicknessMM,
        relief: relief
    )

    let directory = options.output.deletingLastPathComponent()
    if !directory.path.isEmpty {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    try writeSTL(mesh, to: options.output)

    let bodyStats = solidStats(body)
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
    print(String(
        format: "След орнамента: %.1f мм²; рельеф %@: объём тела изменился на %+.1f мм³",
        abs(footprint.area),
        options.mode == .emboss ? "выпуклый" : "вдавленный",
        stats.volumeMM3 - bodyStats.volumeMM3
    ))
}

// MARK: - Подкоманда `word`

/// Разбирает аргументы подкоманды `word`.
func parseWordOptions(_ arguments: [String]) throws -> WordOptions {
    var options = WordOptions()
    var index = 0

    if let first = arguments.first, !first.hasPrefix("--") {
        options.text = first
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
        case "--ornament":
            let raw = try value()
            let parts = raw.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let letterIndex = Int(parts[0].trimmingCharacters(in: .whitespaces)),
                  !parts[1].trimmingCharacters(in: .whitespaces).isEmpty else {
                throw UsageError(message: "Орнамент «\(raw)» должен быть задан как <индекс буквы>=<файл.svg>.")
            }
            options.ornaments.append((index: letterIndex, identifier: String(parts[1])))
        case "--font":
            options.fontName = try value()
        case "--height":
            options.heightMM = try number(for: argument, value: try value())
        case "--thickness":
            options.thicknessMM = try number(for: argument, value: try value())
        case "--roundness":
            options.roundnessMM = try number(for: argument, value: try value())
        case "--expansion":
            options.expansionMM = try number(for: argument, value: try value())
        case "--spacing":
            options.letterSpacingMM = try number(for: argument, value: try value())
        case "--fit":
            options.fitToPlate = true
        case "--ornament-size":
            options.ornamentSizeMM = try number(for: argument, value: try value())
        case "--depth":
            options.depthMM = try number(for: argument, value: try value())
        case "--softness":
            options.softnessMM = try number(for: argument, value: try value())
        case "--margin":
            options.edgeMarginMM = try number(for: argument, value: try value())
        case "--mode":
            let raw = try value()
            guard let mode = ReliefSpec.Mode(rawValue: raw) else {
                throw UsageError(message: "Режим «\(raw)» неизвестен: ожидается emboss или deboss.")
            }
            options.mode = mode
        case "--out":
            options.output = URL(fileURLWithPath: try value())
        default:
            throw UsageError(message: "Неизвестный аргумент «\(argument)».")
        }
        index += 1
    }

    guard !options.text.isEmpty else {
        throw UsageError(message: "Не указан текст слова.")
    }

    return options
}

/// Форма орнамента по идентификатору: элемент библиотеки или файл.
func resolveOrnament(_ identifier: String, library: OrnamentLibrary) throws -> OrnamentShape {
    if library.item(id: identifier) != nil {
        return try library.shape(id: identifier)
    }

    let url = URL(fileURLWithPath: identifier)
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw UsageError(message: "Орнамент «\(identifier)» не найден: нет ни элемента библиотеки, ни файла.")
    }

    if url.pathExtension.lowercased() == "svg" {
        let data = try Data(contentsOf: url)
        return try traceOrnament(.svg(data))
    }

    let item = try library.importFile(at: url)
    return try library.shape(id: item.id)
}

/// Собирает слово с орнаментами и записывает его в STL.
func runWord(_ arguments: [String]) throws {
    let options = try parseWordOptions(arguments)

    var ornamentIDs: [Int: String] = [:]
    var ornaments: [Int: OrnamentPlacement] = [:]

    let font = FontRef(postScriptName: options.fontName, fileURL: nil)
    let glyphs = try shapedGlyphs(
        text: options.text,
        font: font,
        capHeightMM: options.heightMM,
        letterSpacingMM: options.letterSpacingMM
    )

    for ornament in options.ornaments {
        ornamentIDs[ornament.index] = ornament.identifier
        guard let item = glyphs.first(where: { $0.index == ornament.index }) else {
            throw UsageError(message: "В тексте нет буквы с индексом \(ornament.index).")
        }
        let outline = try glyphOutline(
            glyph: item.glyph,
            font: font,
            capHeightMM: options.heightMM
        )
        ornaments[ornament.index] = defaultOrnamentPlacement(
            outline: outline,
            sizeMM: options.ornamentSizeMM
        )
    }

    let project = Project(
        text: options.text,
        font: font,
        shape: LetterShape(
            capHeightMM: options.heightMM,
            thicknessMM: options.thicknessMM,
            roundnessMM: options.roundnessMM,
            strokeExpansionMM: options.expansionMM
        ),
        letterSpacingMM: options.letterSpacingMM,
        relief: ReliefSpec(
            mode: options.mode,
            depthMM: options.depthMM,
            softnessMM: options.softnessMM,
            edgeMarginMM: options.edgeMarginMM
        ),
        ornaments: ornaments,
        ornamentIDs: ornamentIDs,
        fitToPlate: options.fitToPlate
    )

    let library = OrnamentLibrary()
    let build = try buildWord(project) { identifier in
        try resolveOrnament(identifier, library: library)
    }

    let directory = options.output.deletingLastPathComponent()
    if !directory.path.isEmpty {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    try writeSTL(build.mesh, to: options.output)

    print(String(
        format: "Готово: %@ — букв %d, треугольников %d, вершин %d, объём %.1f мм³",
        options.output.path,
        build.letterMeshes.count,
        build.stats.triangleCount,
        build.stats.vertexCount,
        build.stats.volumeMM3
    ))
    print(String(
        format: "Габариты: %.2f × %.2f × %.2f мм (z от %.2f до %.2f), замкнуто: %@",
        build.stats.bounds.max.x - build.stats.bounds.min.x,
        build.stats.bounds.max.y - build.stats.bounds.min.y,
        build.stats.bounds.max.z - build.stats.bounds.min.z,
        build.stats.bounds.min.z,
        build.stats.bounds.max.z,
        build.stats.isClosed ? "да" : "нет"
    ))
    print(String(
        format: "Раскладка: %d букв, ширина %.2f мм, масштаб %.4f",
        build.layout.letters.count,
        build.layout.bounds.width,
        build.layout.scale
    ))
    if !ornamentIDs.isEmpty {
        let list = ornamentIDs.keys.sorted().map { "\($0)" }.joined(separator: ", ")
        print("Орнаменты на буквах: \(list)")
    }
}

// MARK: - Точка входа

let arguments = Array(CommandLine.arguments.dropFirst())

do {
    // Встроенный шрифт должен быть зарегистрирован до чтения контуров.
    BundledFonts.registerAll()

    guard let command = arguments.first else {
        throw UsageError(message: "Не указана подкоманда.")
    }
    switch command {
    case "letter":
        try runLetter(Array(arguments.dropFirst()))
    case "ornament":
        try runOrnament(Array(arguments.dropFirst()))
    case "word":
        try runWord(Array(arguments.dropFirst()))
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
