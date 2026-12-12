import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BubwordsCore

/// Основной экран редактора: слева слово и буквы, в центре превью,
/// справа параметры рельефа, внизу — экспорт и предупреждения.
struct EditorView: View {

    /// Модель редактора.
    @Bindable var model: EditorModel

    /// Вид сверху вместо трёхмерного.
    @State private var topDown = false

    /// Формат экспорта.
    @State private var exportFormat: ExportFormat = .stl

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                WordPanel(model: model)
                    .frame(minHeight: 300)
                Divider()
                LettersPanel(model: model)
            }
            .navigationSplitViewColumnWidth(min: 260, ideal: 290, max: 360)
        } detail: {
            HSplitView {
                VStack(spacing: 0) {
                    Preview3DView(mesh: model.preview, topDown: topDown)
                        .frame(minWidth: 420, minHeight: 320)
                    Divider()
                    bottomBar
                }
                .frame(minWidth: 480)

                Divider()

                InspectorPanel(model: model)
                    .frame(minWidth: 250, idealWidth: 280, maxWidth: 360)
            }
        }
        .navigationTitle("Bubwords")
        .toolbar {
            ToolbarItemGroup {
                Button {
                    topDown.toggle()
                } label: {
                    Label(topDown ? "Вид 3D" : "Сверху", systemImage: topDown ? "cube" : "square.grid.3x3")
                }
                .help("Переключить вид превью")

                Button {
                    rebuild()
                } label: {
                    Label("Пересобрать", systemImage: "arrow.clockwise")
                }
                .help("Пересобрать превью")
            }
        }
    }

    // MARK: - Нижняя панель

    /// Панель экспорта и предупреждений печати.
    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("Формат", selection: $exportFormat) {
                    ForEach(ExportFormat.allCases, id: \.self) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .frame(width: 110)

                Button("Экспорт…") {
                    export()
                }
                .disabled(model.preview == nil)

                if model.isBuilding {
                    ProgressView()
                        .controlSize(.small)
                    Text("Сборка…")
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            if !model.warnings.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(model.warnings.enumerated()), id: \.offset) { _, warning in
                            Label(BubwordsCore.message(for: warning), systemImage: "exclamationmark.triangle")
                                .font(.callout)
                                .foregroundStyle(.orange)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
            }
        }
        .padding(12)
    }

    // MARK: - Действия

    /// Пересобирает превью.
    private func rebuild() {
        model.rebuild()
    }

    /// Экспорт тела в выбранный формат.
    private func export() {
        let panel = NSSavePanel()
        panel.title = "Экспорт модели"
        panel.nameFieldStringValue = "\(model.project.text.isEmpty ? "bubwords" : model.project.text).\(exportFormat.fileExtension)"
        panel.allowedContentTypes = exportFormat.contentTypes

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try model.export(to: url, format: exportFormat)
        } catch {
            model.reportError("Не удалось экспортировать: \(error.localizedDescription)")
        }
    }
}
