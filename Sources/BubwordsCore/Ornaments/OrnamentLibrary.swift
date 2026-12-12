import Foundation
import CoreGraphics
import ImageIO

/// Категория орнамента.
///
/// Категория `patterns` собирается не из файлов, а из процедурных узоров
/// (`PatternKind`); остальные категории — из встроенных SVG Twemoji.
public enum OrnamentCategory: String, CaseIterable, Sendable, Codable {
    case animals
    case plants
    case space
    case transport
    case food
    case sport
    case symbols
    case patterns
}

/// Элемент библиотеки орнаментов.
public struct OrnamentItem: Sendable, Equatable, Identifiable {
    /// Источник орнамента.
    ///
    /// - `bundledSVG(String)` — файл-источник: для встроенных элементов это
    ///   имя SVG-файла в ресурсах пакета, для импортированных — имя файла
    ///   пользователя (форма всегда получается через `OrnamentLibrary.shape(id:)`);
    /// - `pattern(PatternKind)` — процедурный узор.
    public enum Kind: Sendable, Equatable {
        case bundledSVG(String)
        case pattern(PatternKind)
    }

    /// Уникальный идентификатор элемента.
    public let id: String

    /// Русское название орнамента.
    public let name: String

    /// Категория, в которой показывается элемент.
    public let category: OrnamentCategory

    /// Источник орнамента.
    public let kind: Kind

    public init(id: String, name: String, category: OrnamentCategory, kind: Kind) {
        self.id = id
        self.name = name
        self.category = category
        self.kind = kind
    }
}

/// Ошибки библиотеки орнаментов.
public enum OrnamentLibraryError: Error, Equatable {
    /// Элемента с таким идентификатором нет.
    case unknownItem(String)

    /// Тип файла не поддерживается: поддерживаются SVG и PNG.
    case unsupportedFileType

    /// Файл не удалось прочитать как изображение.
    case unreadableFile
}

/// Библиотека орнаментов: встроенные SVG Twemoji, процедурные узоры и
/// импортированные пользователем файлы.
///
/// ## Потокобезопасность
///
/// Библиотека — структура, но её изменяемое состояние (кэш форм и
/// импортированные элементы) лежит в ссылочном объекте `Storage`,
/// защищённом `NSLock`. Поэтому `OrnamentLibrary` остаётся `Sendable`
/// (а копии структуры делят одно состояние), а `importFile(at:)` не обязан
/// быть `mutating`.
public struct OrnamentLibrary: Sendable {

    /// Хранилище состояния библиотеки.
    ///
    /// `@unchecked Sendable` — обоснованно: всё изменяемое состояние
    /// (элементы, кэш форм, источники импортированных файлов) защищено
    /// единственным `NSLock`, наружу отдаются только копии значений.
    private final class Storage: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [OrnamentItem] = []
        private var itemsByID: [String: OrnamentItem] = [:]
        private var importedSources: [String: OrnamentSource] = [:]
        private var shapeCache: [String: OrnamentShape] = [:]

        /// Заменяет встроенный список элементов.
        func setBundled(_ items: [OrnamentItem]) {
            lock.lock()
            defer { lock.unlock() }
            self.items = items
            self.itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }

        func allItems() -> [OrnamentItem] {
            lock.lock()
            defer { lock.unlock() }
            return items
        }

        func item(id: String) -> OrnamentItem? {
            lock.lock()
            defer { lock.unlock() }
            return itemsByID[id]
        }

        func addImported(item: OrnamentItem, source: OrnamentSource) {
            lock.lock()
            defer { lock.unlock() }
            items.removeAll { $0.id == item.id }
            items.append(item)
            itemsByID[item.id] = item
            importedSources[item.id] = source
        }

        func importedSource(id: String) -> OrnamentSource? {
            lock.lock()
            defer { lock.unlock() }
            return importedSources[id]
        }

        /// Уникальный идентификатор импортированного элемента.
        ///
        /// Два файла с одинаковым именем получают разные идентификаторы,
        /// чтобы импорт второго не затирал первый.
        func uniqueImportedID(baseName: String) -> String {
            lock.lock()
            defer { lock.unlock() }
            let stem = baseName.isEmpty ? "ornament" : baseName
            var candidate = "imported-\(stem)"
            var counter = 2
            while itemsByID[candidate] != nil {
                candidate = "imported-\(stem)-\(counter)"
                counter += 1
            }
            return candidate
        }

        func cachedShape(id: String) -> OrnamentShape? {
            lock.lock()
            defer { lock.unlock() }
            return shapeCache[id]
        }

        func storeShape(id: String, shape: OrnamentShape) {
            lock.lock()
            defer { lock.unlock() }
            shapeCache[id] = shape
        }
    }

    private let storage: Storage

    /// Создаёт библиотеку и загружает встроенный индекс орнаментов.
    public init() {
        let storage = Storage()
        self.storage = storage

        var loaded: [OrnamentItem] = []
        for entry in OrnamentLibrary.loadIndex() {
            guard let category = OrnamentCategory(rawValue: entry.category) else { continue }
            loaded.append(OrnamentItem(
                id: entry.id,
                name: entry.name,
                category: category,
                kind: .bundledSVG(entry.file)
            ))
        }

        // Процедурные узоры: категория «patterns».
        for kind in PatternKind.allCases {
            loaded.append(OrnamentItem(
                id: "pattern-\(kind.rawValue)",
                name: OrnamentLibrary.patternName(kind),
                category: .patterns,
                kind: .pattern(kind)
            ))
        }

        storage.setBundled(loaded)
    }

    /// Элементы библиотеки; `nil` — все категории сразу.
    public func items(in category: OrnamentCategory?) -> [OrnamentItem] {
        let all = storage.allItems()
        guard let category else { return all }
        return all.filter { $0.category == category }
    }

    /// Элемент по идентификатору.
    public func item(id: String) -> OrnamentItem? {
        storage.item(id: id)
    }

    /// Форма орнамента в миллиметрах.
    ///
    /// Результат кэшируется: повторный вызов для того же идентификатора
    /// трассировку не повторяет.
    ///
    /// - Throws: `OrnamentLibraryError.unknownItem`, если элемента нет.
    public func shape(id: String) throws -> OrnamentShape {
        if let cached = storage.cachedShape(id: id) {
            return cached
        }

        guard let item = storage.item(id: id) else {
            throw OrnamentLibraryError.unknownItem(id)
        }

        let shape: OrnamentShape
        switch item.kind {
        case .pattern(let kind):
            shape = patternOrnament(kind, sizeMM: 100, seed: 0)
        case .bundledSVG(let file):
            if let source = storage.importedSource(id: id) {
                shape = try traceOrnament(source)
            } else {
                guard let data = OrnamentLibrary.bundledSVGData(named: file) else {
                    throw OrnamentLibraryError.unreadableFile
                }
                shape = try traceOrnament(.svg(data))
            }
        }

        storage.storeShape(id: id, shape: shape)
        return shape
    }

    /// Импортирует пользовательский файл (SVG или PNG) в библиотеку.
    ///
    /// Элемент доступен до конца работы программы: `items(in:)` показывает
    /// его как обычный элемент, `shape(id:)` даёт его форму.
    ///
    /// - Throws: `OrnamentLibraryError.unsupportedFileType`, если расширение
    ///   файла не SVG и не PNG.
    @discardableResult
    public func importFile(at url: URL) throws -> OrnamentItem {
        let source: OrnamentSource
        switch url.pathExtension.lowercased() {
        case "svg":
            guard let data = try? Data(contentsOf: url) else {
                throw OrnamentLibraryError.unreadableFile
            }
            source = .svg(data)
        case "png":
            guard let image = OrnamentLibrary.loadPNG(at: url) else {
                throw OrnamentLibraryError.unreadableFile
            }
            source = .raster(image)
        default:
            throw OrnamentLibraryError.unsupportedFileType
        }

        let fileName = url.lastPathComponent
        let baseName = url.deletingPathExtension().lastPathComponent
        let item = OrnamentItem(
            id: storage.uniqueImportedID(baseName: baseName),
            name: baseName.isEmpty ? fileName : baseName,
            category: .symbols,
            kind: .bundledSVG(fileName)
        )

        storage.addImported(item: item, source: source)
        return item
    }

    /// Текст лицензии на встроенную графику Twemoji.
    ///
    /// Показывается в разделе «О программе»: графика распространяется по
    /// лицензии Creative Commons Attribution 4.0.
    public static var licenseText: String? {
        guard let url = Bundle.module.url(
            forResource: "LICENSE-twemoji",
            withExtension: "txt",
            subdirectory: "Ornaments"
        ) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    // MARK: - Внутреннее

    /// Запись встроенного индекса.
    private struct IndexEntry: Decodable {
        let id: String
        let name: String
        let category: String
        let file: String
    }

    /// Читает встроенный `index.json`.
    private static func loadIndex() -> [IndexEntry] {
        guard let url = Bundle.module.url(
            forResource: "index",
            withExtension: "json",
            subdirectory: "Ornaments"
        ) else {
            return []
        }
        guard let data = try? Data(contentsOf: url) else {
            return []
        }
        let entries = (try? JSONDecoder().decode([IndexEntry].self, from: data)) ?? []
        return entries
    }

    /// Данные встроенного SVG-файла.
    private static func bundledSVGData(named file: String) -> Data? {
        let name = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        guard let url = Bundle.module.url(
            forResource: name,
            withExtension: ext.isEmpty ? "svg" : ext,
            subdirectory: "Ornaments"
        ) else {
            return nil
        }
        return try? Data(contentsOf: url)
    }

    /// Загружает PNG в `CGImage`.
    private static func loadPNG(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Русское название процедурного узора.
    private static func patternName(_ kind: PatternKind) -> String {
        switch kind {
        case .waves: return "Волны"
        case .stripes: return "Полосы"
        case .dots: return "Точки"
        case .honeycomb: return "Соты"
        case .stars: return "Звёзды"
        case .hearts: return "Сердечки"
        }
    }
}
