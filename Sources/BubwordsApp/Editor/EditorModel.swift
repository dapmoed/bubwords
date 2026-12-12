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
    /// Тело не собралось (экспорт).
    case buildFailed(String)

    public var errorDescription: String? {
        switch self {
        case .nothingToExport:
            return "Экспортировать нечего: сначала дождитесь сборки превью."
        case .fontProblem(let detail):
            return detail
        case .buildFailed(let detail):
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

    /// Время последней сборки, секунды (nil — сборки ещё не было).
    public private(set) var lastBuildSeconds: Double?

    /// Текст последней ошибки сборки (пусто — ошибок нет).
    public private(set) var lastError: String?

    /// Библиотека орнаментов.
    public let ornamentLibrary = OrnamentLibrary()

    /// Выбранная буква: индекс символа в исходном тексте.
    ///
    /// Приложение работает с одной буквой, поэтому индекс всегда равен нулю.
    /// Выбор не входит в проект, поэтому он не сохраняется в файле и не
    /// запускает пересборку.
    public var selectedLetterIndex: Int? = 0

    /// Контуры букв в локальной системе координат буквы (без масштаба стола).
    ///
    /// Нужны виду сверху: там орнаменты двигаются в тех же миллиметрах, что и
    /// хранит `OrnamentPlacement`.
    public private(set) var letterOutlines: [Int: GlyphOutline] = [:]

    /// Начало глифа буквы в системе координат текста, мм.
    public private(set) var letterOrigins: [Int: Vec2] = [:]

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

    /// Снимок проекта перед непрерывным жестом (перетаскивание, щипок).
    ///
    /// Пока снимок есть, правки не регистрируются в менеджере отмены по
    /// отдельности: за жест получается одна запись.
    @ObservationIgnored
    private var liveSnapshot: Project?

    /// Отпечаток параметров, от которых зависит геометрия букв.
    @ObservationIgnored
    private var geometryFingerprint: String?

    /// Кэш тел букв: изменение одного орнамента пересобирает только одну
    /// букву, остальные берутся из кэша.
    @ObservationIgnored
    private let buildCache = BuildCache()

    /// Планировщик сборок: задержка после последнего изменения и отмена
    /// предыдущей (устаревшей) сборки.
    @ObservationIgnored
    private let scheduler = BuildScheduler<BuildOutcome>(
        debounce: .nanoseconds(Int(EditorModel.debounceNanoseconds))
    )

    /// Номер текущей сборки: устаревший результат не публикуется.
    @ObservationIgnored
    private var buildGeneration = 0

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
        refreshLetterGeometry()
    }

    /// Проект по умолчанию: кириллический шрифт и короткое слово.
    public static var defaultProject: Project {
        Project(
            text: "Б",
            font: FontRef(postScriptName: BundledFonts.comfortaaBold),
            shape: LetterShape(
                capHeightMM: 70,
                thicknessMM: 26,
                roundnessMM: 12,
                strokeExpansionMM: 4
            ),
            letterSpacingMM: 0
        )
    }

    /// Индекс единственной буквы, с которой работает приложение.
    public static let letterIndex = 0

    /// Задаёт символ буквы: приложение работает с одной буквой за раз.
    public func setLetter(_ character: Character) {
        guard !character.isWhitespace else { return }
        update { $0.text = String(character) }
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
        refreshLetterGeometry()

        // Во время непрерывного жеста отмена регистрируется один раз —
        // в конце жеста (`endLiveEdit`).
        guard liveSnapshot == nil else { return }
        registerUndo(before: before, after: copy)
    }

    /// Пересобирает превью прямо сейчас.
    ///
    /// Сборка откладывается на 150 мс: серия быстрых правок (ползунок толщины)
    /// не должна запускать тяжёлую сборку для каждого изменения. Предыдущая
    /// сборка отменяется, её результат не публикуется.
    ///
    /// Для экрана используется качество `preview` — тело получается легче и
    /// собирается быстрее; для файла — качество `export` (см. `export`).
    public func rebuild() {
        buildTask?.cancel()
        buildGeneration += 1
        let generation = buildGeneration

        isBuilding = true
        lastError = nil

        let snapshot = project
        let library = ornamentLibrary
        let cache = buildCache

        // Планировщик отменяет предыдущую сборку и запускает новую с задержкой.
        let scheduled = scheduler.schedule {
            await EditorModel.build(
                project: snapshot,
                library: library,
                cache: cache,
                quality: .preview
            )
        }

        let started = ContinuousClock.now

        buildTask = Task { @MainActor [weak self] in
            let outcome = await scheduled.value
            // Сборка могла быть отменена (результат — nil) или устареть.
            guard !Task.isCancelled else { return }
            guard let outcome, let self else { return }
            guard generation == self.buildGeneration else { return }

            let duration = started.duration(to: .now)
            let seconds = Double(duration.components.seconds)
                + Double(duration.components.attoseconds) / 1e18
            self.apply(outcome, seconds: seconds)
        }
    }

    /// Ставит пересборку в очередь (с задержкой).
    private func scheduleRebuild() {
        rebuild()
    }

    // MARK: - Орнаменты

    /// Контур буквы (nil — такой буквы нет или шрифт не разобран).
    public func outline(for letterIndex: Int) -> GlyphOutline? {
        letterOutlines[letterIndex]
    }

    /// Высота буквы в локальной системе буквы, мм.
    public func letterHeight(for letterIndex: Int) -> Double {
        letterOutlines[letterIndex]?.bounds.height ?? project.shape.capHeightMM
    }

    /// Текущее положение орнамента на букве.
    ///
    /// Если положение не записано, оно считается по умолчанию: по центру
    /// буквы, размер 60% её высоты.
    public func placement(for letterIndex: Int) -> OrnamentPlacement? {
        guard let identifier = project.ornamentIDs[letterIndex] else { return nil }
        if let stored = project.ornaments[letterIndex] { return stored }

        guard let outline = letterOutlines[letterIndex],
              let shape = try? ornamentLibrary.shape(id: identifier) else { return nil }
        return initialPlacement(for: outline, ornament: shape)
    }

    /// Начальное положение орнамента: по умолчанию — на самой толстой части
    /// буквы, а не в середине её габаритов (там может быть пустота).
    private func initialPlacement(
        for outline: GlyphOutline,
        ornament: OrnamentShape
    ) -> OrnamentPlacement {
        let base = defaultPlacement(for: outline, ornament: ornament)
        guard let point = deepestPoint(in: outline) else { return base }

        var placement = base
        placement.center = Vec2(
            x: point.x - outline.bounds.center.x,
            y: point.y - outline.bounds.center.y
        )
        return placement
    }

    /// Форма орнамента на букве с учётом поворота и зеркала.
    ///
    /// Размер не важен: миниатюра сама вписывает фигуру в рамку.
    public func ornamentShape(for letterIndex: Int) -> OrnamentShape? {
        guard let identifier = project.ornamentIDs[letterIndex] else { return nil }
        guard let shape = try? ornamentLibrary.shape(id: identifier) else { return nil }
        guard let placement = placement(for: letterIndex) else { return shape }

        return transformed(
            shape,
            sizeMM: placement.sizeMM,
            rotationDegrees: placement.rotationDegrees,
            mirrored: placement.mirrored,
            center: Vec2(x: 0, y: 0)
        )
    }

    /// Назначает букве орнамент из библиотеки.
    ///
    /// Положение ставится по умолчанию: по центру буквы.
    public func setOrnament(letterIndex: Int, id: String) {
        guard let outline = letterOutlines[letterIndex] else {
            reportError("Не удалось назначить орнамент: буква не найдена в слове.")
            return
        }
        guard let shape = try? ornamentLibrary.shape(id: id) else {
            reportError("Не удалось назначить орнамент: не удалось прочитать его форму.")
            return
        }

        let placement = initialPlacement(for: outline, ornament: shape)
        update { project in
            project.setOrnament(letterIndex: letterIndex, id: id, placement: placement)
        }
        selectedLetterIndex = letterIndex
    }

    /// Убирает орнамент с буквы.
    public func removeOrnament(letterIndex: Int) {
        update { project in
            project.removeOrnament(letterIndex: letterIndex)
        }
    }

    /// Смещает орнамент относительно центра буквы, мм.
    public func moveOrnament(letterIndex: Int, by delta: Vec2) {
        guard let current = placement(for: letterIndex) else { return }
        let moved = movedPlacement(current, by: delta)
        update { project in
            project.ornaments[letterIndex] = moved
        }
    }

    /// Меняет размер орнамента: больший габарит, мм.
    ///
    /// Размер ограничен диапазоном 5…200% высоты буквы.
    public func resizeOrnament(letterIndex: Int, to sizeMM: Double) {
        guard let current = placement(for: letterIndex) else { return }
        let resized = resizedPlacement(
            current,
            to: sizeMM,
            letterHeightMM: letterHeight(for: letterIndex)
        )
        update { project in
            project.ornaments[letterIndex] = resized
        }
    }

    /// Поворачивает орнамент против часовой стрелки, градусы.
    public func rotateOrnament(letterIndex: Int, by degrees: Double) {
        guard let current = placement(for: letterIndex) else { return }
        let rotated = rotatedPlacement(current, by: degrees)
        update { project in
            project.ornaments[letterIndex] = rotated
        }
    }

    /// Зеркалит орнамент относительно оси Y.
    public func mirrorOrnament(letterIndex: Int) {
        update { project in
            project.mirrorOrnament(letterIndex: letterIndex)
        }
    }

    // MARK: - Непрерывные жесты

    /// Начинает непрерывную правку (перетаскивание, щипок, поворот).
    ///
    /// Пока правка не закончена, в менеджер отмены ничего не пишется.
    public func beginLiveEdit() {
        if liveSnapshot == nil {
            liveSnapshot = project
        }
    }

    /// Заканчивает непрерывную правку: одним действием она попадает в историю.
    public func endLiveEdit() {
        guard let before = liveSnapshot else { return }
        liveSnapshot = nil
        guard before != project else { return }
        registerUndo(before: before, after: project)
    }

    // MARK: - Геометрия букв

    /// Пересчитывает контуры букв, если изменились текст, шрифт или форма.
    ///
    /// Контуры нужны виду сверху и правилам размещения орнамента; они
    /// считаются в локальной системе буквы (без масштаба стола), поэтому
    /// миллиметры совпадают с теми, что хранит `OrnamentPlacement`.
    private func refreshLetterGeometry() {
        let project = self.project
        let fingerprint = [
            project.text,
            project.font.postScriptName,
            project.font.fileURL?.path ?? "",
            String(project.shape.capHeightMM),
            String(project.shape.strokeExpansionMM),
            String(project.letterSpacingMM)
        ].joined(separator: "|")

        guard fingerprint != geometryFingerprint else { return }
        geometryFingerprint = fingerprint

        var outlines: [Int: GlyphOutline] = [:]
        var origins: [Int: Vec2] = [:]

        if let glyphs = try? shapedGlyphs(
            text: project.text,
            font: project.font,
            capHeightMM: project.shape.capHeightMM,
            letterSpacingMM: project.letterSpacingMM
        ) {
            for item in glyphs where !item.character.isWhitespace {
                guard var outline = try? glyphOutline(
                    glyph: item.glyph,
                    font: project.font,
                    capHeightMM: project.shape.capHeightMM
                ) else { continue }
                // Контур показывается с расширением штриха — так вид сверху
                // совпадает с настоящим телом буквы.
                if project.shape.strokeExpansionMM > 0 {
                    outline = (try? expandedOutline(
                        outline,
                        by: project.shape.strokeExpansionMM
                    )) ?? outline
                }
                outlines[item.index] = outline
                origins[item.index] = item.origin
            }
        }

        letterOutlines = outlines
        letterOrigins = origins
    }

    // MARK: - Экспорт

    /// Экспортирует тело слова в файл.
    ///
    /// В файл попадает тело качества `export`: оно точнее и глаже, чем тело
    /// превью. Сборка для файла выполняется целиком, поэтому она занимает
    /// больше времени, чем сборка превью.
    public func export(to url: URL, format: ExportFormat) throws {
        guard preview != nil else {
            throw EditorError.nothingToExport
        }

        let snapshot = project
        let library = ornamentLibrary
        let cache = buildCache

        isBuilding = true
        defer { isBuilding = false }

        let mesh = try Self.exportBody(project: snapshot, library: library, cache: cache)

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
        update { project in
            project = document.project
            // Приложение работает с одной буквой: в старых проектах со словом
            // берём первую букву.
            if let character = project.text.first, !character.isWhitespace {
                project.text = String(character)
            }
        }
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
    private func apply(_ outcome: BuildOutcome, seconds: Double) {
        switch outcome {
        case .success(let mesh, let warnings):
            preview = mesh
            self.warnings = warnings
            lastError = nil
        case .failure(let message):
            lastError = message
        }
        lastBuildSeconds = seconds
        isBuilding = false
    }

    /// Сборка вне главного актора: тело строится в фоновой очереди.
    private nonisolated static func build(
        project: Project,
        library: OrnamentLibrary,
        cache: BuildCache,
        quality: BuildQuality
    ) async -> BuildOutcome {
        await withCheckedContinuation { continuation in
            buildQueue.async {
                continuation.resume(
                    returning: buildSynchronously(
                        project: project,
                        library: library,
                        cache: cache,
                        quality: quality
                    )
                )
            }
        }
    }

    /// Синхронная сборка: тело слова и предупреждения печати.
    private nonisolated static func buildSynchronously(
        project: Project,
        library: OrnamentLibrary,
        cache: BuildCache,
        quality: BuildQuality
    ) -> BuildOutcome {
        do {
            let build = try buildWord(
                project,
                ornamentResolver: { identifier in
                    guard let shape = try? library.shape(id: identifier) else {
                        throw OrnamentLibraryError.unknownItem(identifier)
                    }
                    return shape
                },
                quality: quality,
                cache: cache
            )

            let warnings = computeWarnings(project: project, build: build, library: library)
            return .success(mesh: build.mesh, warnings: warnings)
        } catch {
            return .failure(message: describe(error))
        }
    }

    /// Тело для экспорта: качество `export`.
    ///
    /// Сборка идёт в фоновой очереди, вызывающий поток ждёт результата.
    private nonisolated static func exportBody(
        project: Project,
        library: OrnamentLibrary,
        cache: BuildCache
    ) throws -> TriangleMesh {
        let box = ResultBox<TriangleMesh>()
        let semaphore = DispatchSemaphore(value: 0)

        buildQueue.async {
            do {
                let mesh = try exportMesh(
                    project,
                    ornamentResolver: { identifier in
                        guard let shape = try? library.shape(id: identifier) else {
                            throw OrnamentLibraryError.unknownItem(identifier)
                        }
                        return shape
                    },
                    cache: cache
                )
                box.value = .success(mesh)
            } catch {
                box.value = .failure(EditorError.buildFailed(describe(error)))
            }
            semaphore.signal()
        }

        semaphore.wait()

        guard let result = box.value else {
            throw EditorError.nothingToExport
        }
        return try result.get()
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

/// Ящик для результата фоновой сборки.
///
/// Замыкание `DispatchQueue.async` — `@Sendable`, поэтому обычную переменную
/// оно менять не может: результат кладётся в объект с замком.
private final class ResultBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Result<Value, Error>?

    var value: Result<Value, Error>? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            stored = newValue
            lock.unlock()
        }
    }
}
