import SwiftUI
import AppKit
import CoreText
import UniformTypeIdentifiers
import BubwordsCore

/// Панель буквы: символ, шрифт и форма тела.
///
/// Приложение работает с одной буквой: у неё свои высота, толщина,
/// скругление, орнамент и рельеф.
struct LetterPanel: View {

    /// Модель редактора.
    @Bindable var model: EditorModel

    /// Текст последней ошибки загрузки шрифта.
    @State private var fontError: String?

    var body: some View {
        Form {
            Section("Буква") {
                TextField("Символ", text: letterBinding)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 20, weight: .semibold))

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 32), spacing: 4)],
                    spacing: 4
                ) {
                    ForEach(Self.quickLetters, id: \.self) { character in
                        Button {
                            model.setLetter(character)
                        } label: {
                            Text(String(character))
                                .font(.system(size: 14, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 2)
                        }
                        .buttonStyle(.borderless)
                        .help("Буква «\(character)»")
                    }
                }
            }

            Section("Шрифт") {
                Picker("Начертание", selection: fontBinding) {
                    ForEach(BundledFonts.catalog, id: \.name) { entry in
                        Text(entry.title).tag(entry.name)
                    }
                    if !model.loadedFonts.isEmpty {
                        Section("Загруженные") {
                            ForEach(model.loadedFonts, id: \.postScriptName) { font in
                                Text(font.postScriptName).tag(font.postScriptName)
                            }
                        }
                    }
                }
                Button("Загрузить шрифт…") {
                    loadFont()
                }
                if let fontError {
                    Text(fontError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Форма") {
                LabeledContent("Высота") {
                    slider(value: capHeightBinding, range: 30...140, step: 1)
                }
                LabeledContent("Толщина") {
                    slider(value: thicknessBinding, range: 6...45, step: 0.5)
                }
                LabeledContent("Выпуклость") {
                    slider(value: roundnessBinding, range: 0...25, step: 0.5)
                }
                .help("Насколько круглый получается верх буквы: чем больше, тем полнее купол")
                LabeledContent("Толщина штриха") {
                    slider(value: expansionBinding, range: 0...6, step: 0.1)
                }
                .help("Штрих буквы становится массивнее, концы — круглее")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Связи

    /// Связь символа буквы: в поле можно ввести один любой символ.
    private var letterBinding: Binding<String> {
        Binding(
            get: { model.project.text },
            set: { value in
                guard let character = value.first, !character.isWhitespace else { return }
                model.setLetter(character)
            }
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

    private var expansionBinding: Binding<Double> {
        Binding(
            get: { model.project.shape.strokeExpansionMM },
            set: { value in model.update { $0.shape.strokeExpansionMM = value } }
        )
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

    // MARK: - Шрифты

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

    // MARK: - Данные

    /// Буквы быстрого выбора: русский алфавит и латиница.
    static let quickLetters: [Character] = {
        let russian = Array("АБВГДЕЖЗИКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ")
        let latin = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return russian + latin
    }()
}
