import Foundation
import CoreText
import Observation
import UniformTypeIdentifiers
import BubwordsCore
import BubwordsGeometry

/// Формат экспорта тела слова.
public enum ExportFormat: String, CaseIterable, Sendable {
    /// Бинарный STL.
    case stl
    /// 3MF (для Bambu Studio).
    case threeMF

    /// Расширение файла.
    public var fileExtension: String {
        switch self {
        case .stl: return "stl"
        case .threeMF: return "3mf"
        }
    }

    /// Типы файлов, которые можно выбрать в панели сохранения.
    public var contentTypes: [UTType] {
        switch self {
        case .stl:
            return [UTType(filenameExtension: "stl") ?? .data]
        case .threeMF:
            return [UTType(filenameExtension: "3mf") ?? .data]
        }
    }

    /// Название формата для интерфейса.
    public var displayName: String {
        switch self {
        case .stl: return "STL"
        case .threeMF: return "3MF"
        }
    }
}

/// Ошибки редактора.
public enum EditorError: LocalizedError {
    /// Экспортировать нечего: превью ещё не собрано.
    case nothingToExport
    /// Шрифт не найден или не содержит нужных символов.
    case fontProblem(String)

    public var errorDescription: String? {
        switch self {
        case .nothingToExport:
            return "Экспортировать нечего: сначала дождитесь сборки превью."
        case .fontProblem(let detail):
            return detail
        }
    }
}

/// Состояние редактора: проект, превью и предупреждения печати.
///
/// Сборка тела идёт в фоновой очереди: `buildWord` занимает секунды, поэтому
/// интерфейс не должен ждать её на главном акторе. Результат публикуется
/// на главном акторе, а устаревшая сборка отменяется.
@MainActor
@Observable
public final class EditorModel {

    /// Модель проекта.
    ///
    /// Изменять через `update(_:)`: только там ставится пересборка и
    /// регистрируется отмена изменения.
    public var project: Project {
        didSet {
            guard project != oldValue else { return }
            scheduleRebuild()
        }
    }

    /// Последняя собранная сетка слова.
    public private(set) var preview: TriangleMesh?

    /// Предупреждения печати для текущего проекта.
    public private(set) var warnings: [PrintWarning] = []

    /// Идёт ли сборка в фоне.
    public private(set) var isBuilding = false

    /// Текст последней ошибки сборки (пусто — ошибок нет).
    public private(set) var lastError: String?

    /// Библиотека орнаментов.
    public let ornamentLibrary = OrnamentLibrary()

    /// Шрифты, загруженные пользователем.
    public var loadedFonts: [FontRef] = []

    /// Менеджер отмены изменений.
    public let undoManager = UndoManager()

    /// Цель для действий отмены: живёт вместе с моделью (см. `registerUndo`).
    @ObservationIgnored
    private let undoProxy = UndoProxy()

    /// Задача текущей сборки.
    @ObservationIgnored
    private var buildTask: Task<Void, Never>?

    /// Очередь сборки: сериальная, поэтому две сборки не идут одновременно.
    @ObservationIgnored
    nonisolated static let buildQueue = DispatchQueue(label: "bubwords.build", qos: .userInitiated)

    /// Задержка перед сборкой: серия быстрых правок не должна запускать
    /// тяжёлую сборку для каждого изменения.
    @ObservationIgnored
    private static let debounceNanoseconds: UInt64 = 150_000_000

    public init(project: Project = EditorModel.defaultProject) {
        self.project = project
        undoProxy.model = self
    }

    /// Проект по умолчанию: кириллический шрифт и короткое слово.
    public static var defaultProject: Project {
        Project(
            text: "ТЕСТ",
            font: FontRef(postScriptName: "Arial-BoldMT"),
            shape: LetterShape(capHeightMM: 70, thicknessMM: 22, roundnessMM: 8),
            letterSpacingMM: 1
        )
    }

    // MARK: - Правки

    /// Меняет проект и ставит пересборку в очередь.
    ///
    /// Изменение можно отменить: в менеджер отмены кладётся снимок проекта
    /// до правки.
    public func update(_ mutate: (inout Project) -> Void) {
        let before = project
        var copy = project
        mutate(&copy)
        guard copy != before else { return }

        project = copy
        registerUndo(before: before, after: copy)
    }

    /// Пересобирает превью прямо сейчас.
    public func rebuild() {
        buildTask?.cancel()
        isBuilding = true
        lastError = nil

        let snapshot = project
        let library = ornamentLibrary

        buildTask = Task { [weak self] in
            // Пауза перед сборкой: короткие правки не запускают её дважды.
            try? await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            guard !Task.isCancelled else { return }

            let outcome = await Self.build(project: snapshot, library: library)
            guard !Task.isCancelled else { return }
            guard let self else { return }

            self.apply(outcome)
        }
    }

    /// Ставит пересборку в очередь (с задержкой).
    private func scheduleRebuild() {
        rebuild()
    }

    // MARK: - Экспорт

    /// Экспортирует собранное тело в файл.
    public func export(to url: URL, format: ExportFormat) throws {
        guard let mesh = preview else {
            throw EditorError.nothingToExport
        }

        switch format {
        case .stl:
            try writeSTL(mesh, to: url)
        case .threeMF:
            let name = project.text.trimmingCharacters(in: .whitespacesAndNewlines)
            try writeThreeMF(mesh, to: url, objectName: name.isEmpty ? "bubwords" : name)
        }
    }

    /// Сообщает об ошибке в интерфейсе.
    public func reportError(_ message: String) {
        lastError = message
    }

    /// Загружает проект из файла документа.
    public func load(document: ProjectDocument) {
        update { $0 = document.project }
    }

    /// Регистрирует шрифт из файла и добавляет его в список.
    public func loadFont(at url: URL) throws {
        let reference = try registerFont(at: url)
        loadedFonts.append(reference)
        update { $0.font = reference }
    }

    /// Сохраняет проект в файл документа.
    public func save(to url: URL) throws {
        let data = try ProjectDocument(project: project).encoded()
        try data.write(to: url)
    }

    // MARK: - Отмена изменений

    /// Регистрирует отмену правки: снимок «до» восстанавливается, а «после»
    /// становится обратным действием.
    ///
    /// Цель (`UndoProxy`) одна на модель: `UndoManager` не удерживает цель
    /// сам, поэтому локальный объект к моменту отмены уже был бы освобождён,
    /// и приведение к типу упало бы с ловушкой.
    private func registerUndo(before: Project, after: Project) {
        undoManager.registerUndo(withTarget: undoProxy) { target in
            guard let model = target.model else { return }
            model.project = before
            model.registerUndo(before: after, after: before)
            model.undoManager.setActionName("Изменение параметров")
        }
        undoManager.setActionName("Изменение параметров")
    }

    // MARK: - Сборка

    /// Результат фоновой сборки.
    private enum BuildOutcome: Sendable {
        case success(mesh: TriangleMesh, warnings: [PrintWarning])
        case failure(message: String)
    }

    /// Публикация результата сборки.
    private func apply(_ outcome: BuildOutcome) {
        switch outcome {
        case .success(let mesh, let warnings):
            preview = mesh
            self.warnings = warnings
            lastError = nil
        case .failure(let message):
            lastError = message
        }
        isBuilding = false
    }

    /// Сборка вне главного актора: тело строится в фоновой очереди.
    private nonisolated static func build(
        project: Project,
        library: OrnamentLibrary
    ) async -> BuildOutcome {
        await withCheckedContinuation { continuation in
            buildQueue.async {
                continuation.resume(returning: buildSynchronously(project: project, library: library))
            }
        }
    }

    /// Синхронная сборка: тело слова и предупреждения печати.
    private nonisolated static func buildSynchronously(
        project: Project,
        library: OrnamentLibrary
    ) -> BuildOutcome {
        do {
            let build = try buildWord(project) { identifier in
                guard let shape = try? library.shape(id: identifier) else {
                    throw OrnamentLibraryError.unknownItem(identifier)
                }
                return shape
            }

            let warnings = computeWarnings(project: project, build: build, library: library)
            return .success(mesh: build.mesh, warnings: warnings)
        } catch {
            return .failure(message: describe(error))
        }
    }

    /// Русское описание ошибки сборки.
    private nonisolated static func describe(_ error: Error) -> String {
        switch error {
        case let error as FontError:
            switch error {
            case .fontNotFound(let name):
                return "Шрифт «\(name)» не найден."
            case .glyphUnavailable(let character):
                return "В шрифте нет символа «\(character)»."
            }
        case LayoutError.emptyText:
            return "Введите слово: разбирать нечего."
        case GeometryError.emptyOutline:
            return "Не удалось построить тело: пустой контур буквы."
        case GeometryError.notManifold:
            return "Не удалось построить тело: геометрия получилась не замкнутой."
        case let error as OrnamentLibraryError:
            return "Ошибка орнамента: \(error)."
        default:
            return "Не удалось собрать тело: \(error.localizedDescription)"
        }
    }

    /// Считает предупреждения печати для собранного слова.
    ///
    /// Контуры берутся в локальной системе координат буквы, орнаменты — в той
    /// же системе, поэтому проверки «орнамент вне буквы» и «тонкие элементы»
    /// считаются корректно.
    private nonisolated static func computeWarnings(
        project: Project,
        build: WordBuild,
        library: OrnamentLibrary
    ) -> [PrintWarning] {
        let layout = build.layout
        let scale = layout.scale
        let capHeight = project.shape.capHeightMM * scale

        // Контуры букв (по порядку букв в раскладке).
        var outlines: [GlyphOutline] = []
        var outlinesByIndex: [Int: GlyphOutline] = [:]
        if let glyphs = try? shapedGlyphs(
            text: project.text,
            font: project.font,
            capHeightMM: capHeight,
            letterSpacingMM: project.letterSpacingMM
        ) {
            var glyphByIndex: [Int: CGGlyph] = [:]
            for item in glyphs {
                glyphByIndex[item.index] = item.glyph
            }
            for letter in layout.letters {
                guard let glyph = glyphByIndex[letter.index] else { continue }
                guard let outline = try? glyphOutline(
                    glyph: glyph,
                    font: project.font,
                    capHeightMM: capHeight
                ) else { continue }
                outlines.append(outline)
                outlinesByIndex[letter.index] = outline
            }
        }

        // Орнаменты и их следы на буквах.
        var ornaments: [Int: OrnamentShape] = [:]
        var footprints: [Int: [[Vec2]]] = [:]

        for letter in layout.letters {
            guard let identifier = project.ornamentIDs[letter.index] else { continue }
            guard let shape = try? library.shape(id: identifier) else { continue }
            ornaments[letter.index] = shape

            let outline = outlinesByIndex[letter.index]
            let placement = project.ornaments[letter.index]
                ?? (outline.map { defaultOrnamentPlacement(outline: $0) })
                ?? OrnamentPlacement(center: Vec2(x: 0, y: 0), sizeMM: 20)

            let center = Vec2(
                x: (outline?.bounds.center.x ?? 0) + placement.center.x * scale,
                y: (outline?.bounds.center.y ?? 0) + placement.center.y * scale
            )
            let placed = transformed(
                shape,
                sizeMM: placement.sizeMM * scale,
                rotationDegrees: placement.rotationDegrees,
                mirrored: placement.mirrored,
                center: center
            )
            footprints[letter.index] = placed.contours
        }

        return printabilityWarnings(
            project: project,
            layout: layout,
            outlines: outlines,
            ornaments: ornaments,
            footprints: footprints
        )
    }
}

/// Слабая ссылка на модель: нужна менеджеру отмены, чтобы не удерживать
/// модель изнутри.
private final class UndoProxy {
    weak var model: EditorModel?
}
