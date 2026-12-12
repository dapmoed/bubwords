import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BubwordsCore

/// Что показывается в центре редактора.
enum CenterMode: String, CaseIterable, Identifiable {
    /// Трёхмерное превью собранного тела.
    case preview3D
    /// Вид сверху: расстановка орнамента.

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

/// Основной экран редактора одной буквы.
///
/// Слева — трёхмерное превью (основное место), справа — все настройки:
/// буква, шрифт, форма, рельеф и орнамент.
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
        VStack(spacing: 0) {
            header
            Divider()
            HSplitView {
                VStack(spacing: 0) {
                    center
                    Divider()
                    bottomBar
                }
                .frame(minWidth: 520, minHeight: 420)

                settings
                    .frame(minWidth: 300, idealWidth: 340, maxWidth: 440)
            }
        }
    }

    // MARK: - Шапка

    /// Компактная шапка: название, режим просмотра и пересборка.
    ///
    /// Системный заголовок окна скрыт (`hiddenTitleBar`), поэтому в шапке есть
    /// свободное место под кнопки окна.
    private var header: some View {
        HStack(spacing: 12) {
            Text("Bubwords")
                .font(.headline)

            Text(letterTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)

            Picker("Вид", selection: $centerMode) {
                ForEach(CenterMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)

            Spacer()

            if model.isBuilding {
                ProgressView()
                    .controlSize(.small)
                Text("Сборка…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                model.rebuild()
            } label: {
                Label("Пересобрать", systemImage: "arrow.clockwise")
                    .labelStyle(.iconOnly)
            }
            .help("Пересобрать превью")
        }
        .padding(.leading, 78)
        .padding(.trailing, 14)
        .padding(.top, 26)
        .padding(.bottom, 8)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// Символ редактируемой буквы.
    private var letterTitle: String {
        let text = model.project.text
        guard let character = text.first else { return "—" }
        return String(character)
    }

    // MARK: - Центр

    /// Центр экрана: превью или вид сверху с расстановкой орнамента.
    @ViewBuilder
    private var center: some View {
        switch centerMode {
        case .preview3D:
            Preview3DView(mesh: model.preview, topDown: $topDown)
        case .top:
            TopPlacementView(model: model)
        }
    }

    // MARK: - Настройки справа

    /// Правая колонка: все настройки буквы.
    private var settings: some View {
        ScrollView {
            VStack(spacing: 0) {
                LetterPanel(model: model)
                Divider()
                ReliefPanel(model: model)
                Divider()
                OrnamentPanel(model: model)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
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

                if let seconds = model.lastBuildSeconds {
                    Text(String(format: "Собрано за %.1f с", seconds))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            if let error = model.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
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
                .frame(maxHeight: 90)
            }
        }
        .padding(12)
    }

    // MARK: - Действия

    /// Экспортирует тело в выбранный формат.
    private func export() {
        let panel = NSSavePanel()
        panel.title = "Экспорт модели"
        let letter = model.project.text.trimmingCharacters(in: .whitespacesAndNewlines)
        panel.nameFieldStringValue = "\(letter.isEmpty ? "bubwords" : letter).\(exportFormat.fileExtension)"
        panel.allowedContentTypes = exportFormat.contentTypes

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try model.export(to: url, format: exportFormat)
        } catch {
            model.reportError("Не удалось экспортировать: \(error.localizedDescription)")
        }
    }
}
