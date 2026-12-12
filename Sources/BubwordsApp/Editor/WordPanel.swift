import SwiftUI
import AppKit
import CoreText
import UniformTypeIdentifiers
import BubwordsCore

/// Панель слова: текст, шрифт и форма букв.
struct WordPanel: View {

    /// Модель редактора.
    @Bindable var model: EditorModel

    var body: some View {
        Form {
            Section("Слово") {
                TextField("Текст слова", text: textBinding)
                    .textFieldStyle(.roundedBorder)
                Toggle("Вписать в стол", isOn: fitBinding)
            }

            Section("Шрифт") {
                Picker("Шрифт", selection: fontBinding) {
                    if !model.loadedFonts.isEmpty {
                        Section("Загруженные") {
                            ForEach(model.loadedFonts, id: \.postScriptName) { font in
                                Text(font.postScriptName).tag(font.postScriptName)
                            }
                        }
                    }
                    Section("Рекомендуемые") {
                        ForEach(FontCatalog.recommended) { entry in
                            Text(entry.title).tag(entry.name)
                        }
                    }
                    Section("Системные") {
                        ForEach(FontCatalog.system) { entry in
                            Text(entry.title).tag(entry.name)
                        }
                    }
                }
                Button("Загрузить шрифт…") {
                    loadFont()
                }
                if let error = fontError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Форма букв") {
                LabeledContent("Высота") {
                    slider(value: capHeightBinding, range: 30...120, step: 1)
                }
                LabeledContent("Толщина") {
                    slider(value: thicknessBinding, range: 4...40, step: 0.5)
                }
                LabeledContent("Скругление") {
                    slider(value: roundnessBinding, range: 0...20, step: 0.5)
                }
                LabeledContent("Интервал") {
                    slider(value: spacingBinding, range: -5...20, step: 0.5)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Связи

    private var textBinding: Binding<String> {
        Binding(
            get: { model.project.text },
            set: { value in model.update { $0.text = value } }
        )
    }

    private var fitBinding: Binding<Bool> {
        Binding(
            get: { model.project.fitToPlate },
            set: { value in model.update { $0.fitToPlate = value } }
        )
    }

    private var fontBinding: Binding<String> {
        Binding(
            get: { model.project.font.postScriptName },
            set: { value in model.update { $0.font = FontRef(postScriptName: value) } }
        )
    }

    private var capHeightBinding: Binding<Double> {
        Binding(
            get: { model.project.shape.capHeightMM },
            set: { value in model.update { $0.shape.capHeightMM = value } }
        )
    }

    private var thicknessBinding: Binding<Double> {
        Binding(
            get: { model.project.shape.thicknessMM },
            set: { value in model.update { $0.shape.thicknessMM = value } }
        )
    }

    private var roundnessBinding: Binding<Double> {
        Binding(
            get: { model.project.shape.roundnessMM },
            set: { value in model.update { $0.shape.roundnessMM = value } }
        )
    }

    private var spacingBinding: Binding<Double> {
        Binding(
            get: { model.project.letterSpacingMM },
            set: { value in model.update { $0.letterSpacingMM = value } }
        )
    }

    // MARK: - Шрифты

    /// Текст последней ошибки загрузки шрифта.
    @State private var fontError: String?

    /// Открывает панель выбора файла шрифта и регистрирует шрифт.
    private func loadFont() {
        let panel = NSOpenPanel()
        panel.title = "Загрузить шрифт"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.font]

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try model.loadFont(at: url)
            fontError = nil
        } catch {
            fontError = "Не удалось загрузить шрифт: \(error.localizedDescription)"
        }
    }

    /// Ползунок параметра формы.
    private func slider(value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        HStack(spacing: 8) {
            Slider(value: value, in: range, step: step)
            Text(String(format: "%.1f", value.wrappedValue))
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
                .foregroundStyle(.secondary)
        }
    }
}

/// Каталог системных шрифтов.
enum FontCatalog {

    /// Шрифт в списке.
    struct Entry: Identifiable {
        let name: String
        let title: String

        var id: String { name }
    }

    /// Шрифты с кириллицей — с ними приложение работает по умолчанию.
    static let recommended: [Entry] = [
        Entry(name: "Arial-BoldMT", title: "Arial Bold"),
        Entry(name: "Helvetica-Bold", title: "Helvetica Bold"),
        Entry(name: "ArialRoundedMTBold", title: "Arial Rounded Bold (без кириллицы)"),
        Entry(name: "Verdana-Bold", title: "Verdana Bold"),
        Entry(name: "Verdana", title: "Verdana"),
        Entry(name: "TimesNewRomanPS-Bold", title: "Times New Roman Bold"),
        Entry(name: "TimesNewRomanPSMT", title: "Times New Roman"),
        Entry(name: "Geneva-Bold", title: "Geneva Bold"),
        Entry(name: "Geneva", title: "Geneva"),
        Entry(name: "Courier-Bold", title: "Courier Bold"),
        Entry(name: "Futura-Bold", title: "Futura Bold"),
        Entry(name: "Avenir-Heavy", title: "Avenir Heavy"),
        Entry(name: "AvenirNext-DemiBold", title: "Avenir Next Demi Bold"),
        Entry(name: "PT-Sans-Bold", title: "PT Sans Bold"),
        Entry(name: "TrebuchetMS-Bold", title: "Trebuchet MS Bold")
    ]

    /// Остальные системные шрифты.
    static let system: [Entry] = {
        let recommendedNames = Set(recommended.map(\.name))
        guard let names = CTFontManagerCopyAvailablePostScriptNames() as? [String] else {
            return []
        }
        return names
            .filter { !recommendedNames.contains($0) }
            .sorted()
            .map { Entry(name: $0, title: $0) }
    }()
}
