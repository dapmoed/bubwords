import Foundation

/// Документ проекта: содержимое файла проекта в формате JSON.
///
/// Тип лежит в `BubwordsCore`, потому что это чистые данные: их читают и
/// пишут и слой модели, и слой приложения (см. `BubwordsApp/Editor/ProjectDocument.swift`,
/// где документ получает конформансность `FileDocument`).
public struct ProjectDocument: Sendable, Equatable {

    /// Расширение файла проекта.
    public static let fileExtension = "bubwords"

    /// Идентификатор типа файла проекта.
    public static let contentTypeIdentifier = "com.bubwords.project"

    /// Модель проекта.
    public var project: Project

    public init(project: Project) {
        self.project = project
    }

    /// JSON-представление документа.
    ///
    /// - Parameter prettyPrinted: читаемое форматирование с сортировкой ключей.
    public func encoded(prettyPrinted: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        var formatting: JSONEncoder.OutputFormatting = [.sortedKeys]
        if prettyPrinted {
            formatting.insert(.prettyPrinted)
        }
        encoder.outputFormatting = formatting
        return try encoder.encode(project)
    }

    /// Разбор JSON-документа.
    ///
    /// - Throws: `DecodingError`, если данные не являются проектом.
    public init(decoding data: Data) throws {
        let decoder = JSONDecoder()
        self.project = try decoder.decode(Project.self, from: data)
    }
}

/// Снимок проекта — основа отмены изменений.
///
/// Снимок хранит полное состояние проекта, поэтому восстановление снимка
/// возвращает его к исходному виду без обратных операций.
public struct ProjectSnapshot: Sendable, Equatable {

    /// Состояние проекта на момент снимка.
    public let project: Project

    public init(_ project: Project) {
        self.project = project
    }
}
