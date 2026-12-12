import SwiftUI
import UniformTypeIdentifiers
import BubwordsCore

/// Bubwords — редактор «пухлых» букв с рельефом для 3D-принтера Bambu Lab P1S.
@main
@MainActor
struct BubwordsApp: App {

    /// Модель редактора.
    @State private var model = EditorModel()

    var body: some Scene {
        WindowGroup {
            EditorView(model: model)
                .frame(minWidth: 1100, minHeight: 700)
                .task {
                    // Первая сборка — сразу при открытии окна.
                    model.rebuild()
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Открыть проект…") {
                    ProjectFilePicker.open(into: model)
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            CommandGroup(replacing: .saveItem) {
                Button("Сохранить проект…") {
                    ProjectFilePicker.save(model: model)
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("Экспорт в STL…") {
                    export(format: .stl)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])

                Button("Экспорт в 3MF…") {
                    export(format: .threeMF)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift, .option])
            }

            CommandGroup(replacing: .undoRedo) {
                Button("Отменить изменение") {
                    model.undoManager.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!model.undoManager.canUndo)

                Button("Вернуть изменение") {
                    model.undoManager.redo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.undoManager.canRedo)
            }
        }
    }

    /// Экспорт тела в файл выбранного формата.
    private func export(format: ExportFormat) {
        guard model.preview != nil else {
            model.reportError("Экспортировать нечего: сначала дождитесь сборки превью.")
            return
        }

        let panel = NSSavePanel()
        panel.title = "Экспорт модели"
        let name = model.project.text.trimmingCharacters(in: .whitespacesAndNewlines)
        panel.nameFieldStringValue = "\(name.isEmpty ? "bubwords" : name).\(format.fileExtension)"
        panel.allowedContentTypes = format.contentTypes

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try model.export(to: url, format: format)
        } catch {
            model.reportError("Не удалось экспортировать: \(error.localizedDescription)")
        }
    }
}
