import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BubwordsCore

/// Конформансность `FileDocument` для документа проекта.
///
/// Сам документ (`ProjectDocument`) — чистые данные в `BubwordsCore`: его
/// читают и пишут и модель, и тесты. Здесь документ получает формат файла
/// SwiftUI и панели открытия/сохранения.
extension ProjectDocument: FileDocument {

    /// Тип файла проекта.
    public static var readableContentTypes: [UTType] {
        [UTType(exportedAs: ProjectDocument.contentTypeIdentifier, conformingTo: .json)]
    }

    /// Чтение документа из файла.
    public init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self = try ProjectDocument(decoding: data)
    }

    /// Запись документа в файл.
    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try encoded())
    }
}

/// Открытие и сохранение проекта через стандартные панели macOS.
enum ProjectFilePicker {

    /// Открывает проект и загружает его в модель.
    @MainActor
    static func open(into model: EditorModel) {
        let panel = NSOpenPanel()
        panel.title = "Открыть проект"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = ProjectDocument.readableContentTypes

        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url: url, into: model)
    }

    /// Открывает проект по указанному пути.
    @MainActor
    static func open(url: URL, into model: EditorModel) {
        do {
            let data = try Data(contentsOf: url)
            let document = try ProjectDocument(decoding: data)
            model.load(document: document)
        } catch {
            model.reportError("Не удалось открыть проект: \(error.localizedDescription)")
        }
    }

    /// Сохраняет проект (с выбором файла, если путь не задан).
    @MainActor
    static func save(model: EditorModel, url: URL? = nil) {
        let target: URL
        if let url {
            target = url
        } else {
            let panel = NSSavePanel()
            panel.title = "Сохранить проект"
            panel.nameFieldStringValue = defaultFileName(for: model)
            panel.allowedContentTypes = ProjectDocument.readableContentTypes
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            target = chosen
        }

        do {
            try model.save(to: target)
        } catch {
            model.reportError("Не удалось сохранить проект: \(error.localizedDescription)")
        }
    }

    /// Имя файла по умолчанию — по тексту слова.
    @MainActor
    static func defaultFileName(for model: EditorModel) -> String {
        let text = model.project.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = text.isEmpty ? "проект" : text
        return "\(base).\(ProjectDocument.fileExtension)"
    }
}
