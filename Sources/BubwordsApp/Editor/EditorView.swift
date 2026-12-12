import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BubwordsCore

/// Что показывается в центре редактора.
enum CenterMode: String, CaseIterable, Identifiable {
    /// Трёхмерное превью собранного тела.
    case preview3D
    /// Вид сверху: расстановка орнаментов.
    case top

    var id: String { rawValue }

    /// Название режима для интерфейса.
    var title: String {
        switch self {
        case .preview3D: return "Превью 3D"
        case .top: return "Расстановка"
        }
    }
}

/// Основной экран редактора: слева слово и буквы, в центре превью,
/// справа параметры рельефа, внизу — экспорт и предупреждения.
struct EditorView: View {

    /// Модель редактора.
    @Bindable var model: EditorModel

    /// Вид сверху вместо трёхмерного.
    @State private var topDown = false

    /// Формат экспорта.
    @State private var exportFormat: ExportFormat = .stl

    /// Что показывать в центре: трёхмерное превью или расстановка сверху.
    @State private var centerMode: CenterMode = .preview3D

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
                    center
                        .frame(minWidth: 420, minHeight: 320)
                    Divider()
                    bottomBar
                }
                .frame(minWidth: 480)

                Divider()

                VSplitView {
                    InspectorPanel(model: model)
                        .frame(minHeight: 260)

                    OrnamentBrowser(model: model)
                        .frame(minWidth: 250, idealWidth: 280, maxWidth: 360, minHeight: 200)
                }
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
                .disabled(centerMode != .preview3D)

                Button {
                    rebuild()
                } label: {
                    Label("Пересобрать", systemImage: "arrow.clockwise")
                }
                .help("Пересобрать превью")
            }
        }
    }

    // MARK: - Центр

    /// Переключатель вида в центре экрана.
    private var centerSwitcher: some View {
        Picker("Вид", selection: $centerMode) {
            ForEach(CenterMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 220)
    }

    /// Центр экрана: превью или вид сверху с расстановкой орнаментов.
    @ViewBuilder
    private var center: some View {
        VStack(spacing: 0) {
            centerSwitcher
                .padding(6)

            switch centerMode {
            case .preview3D:
                Preview3DView(mesh: model.preview, topDown: topDown)
            case .top:
                TopPlacementView(model: model)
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
