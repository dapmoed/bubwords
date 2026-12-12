import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BubwordsCore
import BubwordsGeometry

/// Панель орнамента: библиотека, положение и покрытие буквы.
///
/// Орнамент не обязан помещаться на букве: рельеф наносится по той части
/// орнамента, которая закрывает букву, и обрывается по её краю.
struct OrnamentPanel: View {

    /// Модель редактора.
    @Bindable var model: EditorModel

    /// Выбранная категория (nil — все сразу).
    @State private var category: OrnamentCategory?

    /// Текст последней ошибки импорта.
    @State private var importError: String?

    var body: some View {
        Form {
            Section {
                Picker("Категория", selection: $category) {
                    Text("Все").tag(OrnamentCategory?.none)
                    ForEach(OrnamentCategory.allCases, id: \.self) { value in
                        Text(OrnamentPanel.categoryTitle(value)).tag(Optional(value))
                    }
                }
                .labelsHidden()

                if let importError {
                    Text(importError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                library
            } header: {
                HStack {
                    Text("Орнамент")
                    Spacer()
                    Button("Импорт…") {
                        importFile()
                    }
                    .help("Добавить свой орнамент (SVG или PNG)")
                }
            }

            if placement != nil {
                Section("Положение") {
                    LabeledContent("Размер") {
                        slider(value: sizeBinding, range: sizeRange, step: 0.5)
                    }
                    LabeledContent("Поворот") {
                        slider(value: rotationBinding, range: 0...360, step: 1)
                    }
                    Toggle("Зеркалить", isOn: mirrorBinding)

                    if let coverage {
                        LabeledContent("Покрытие буквы", value: coverage)
                    }

                    Button("Убрать орнамент", role: .destructive) {
                        model.removeOrnament(letterIndex: EditorModel.letterIndex)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Сетка миниатюр библиотеки.
    private var library: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 58), spacing: 6)],
                spacing: 6
            ) {
                ForEach(items) { item in
                    thumbnail(for: item)
                }
            }
            .padding(.vertical, 2)
        }
        .frame(height: 190)
    }

    /// Миниатюра орнамента: нажатие назначает его букве.
    private func thumbnail(for item: OrnamentItem) -> some View {
        let isSelected = model.project.ornamentIDs[EditorModel.letterIndex] == item.id
        return Button {
            assign(item)
        } label: {
            VStack(spacing: 3) {
                OrnamentThumbnail(shape: shape(for: item))
                    .frame(height: 36)
                Text(item.name)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Color.accentColor.opacity(0.25) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .help(item.name)
    }

    // MARK: - Данные

    /// Элементы библиотеки выбранной категории.
    private var items: [OrnamentItem] {
        model.ornamentLibrary.items(in: category)
    }

    /// Форма орнамента по элементу библиотеки.
    private func shape(for item: OrnamentItem) -> OrnamentShape? {
        try? model.ornamentLibrary.shape(id: item.id)
    }

    /// Текущее положение орнамента на букве.
    private var placement: OrnamentPlacement? {
        model.placement(for: EditorModel.letterIndex)
    }

    /// Доля буквы, закрытая орнаментом, в процентах.
    ///
    /// Считается по площади: площадь общей части орнамента и буквы делится на
    /// площадь буквы. Орнамент, не попавший на букву, даёт 0 %.
    private var coverage: String? {
        guard let identifier = model.project.ornamentIDs[EditorModel.letterIndex],
              let shape = try? model.ornamentLibrary.shape(id: identifier),
              let placement,
              let outline = model.outline(for: EditorModel.letterIndex) else { return nil }

        let ratio = OrnamentCoverage.ratio(
            outline: outline,
            ornament: shape,
            placement: placement
        )
        return String(format: "%.0f %%", ratio * 100)
    }

    /// Допустимый диапазон размера орнамента, мм.
    private var sizeRange: ClosedRange<Double> {
        let height = model.letterHeight(for: EditorModel.letterIndex)
        guard height > 0 else { return 1...200 }
        return (height * OrnamentPlacementLimits.minSizeRatio)...(height * OrnamentPlacementLimits.maxSizeRatio)
    }

    // MARK: - Связи

    private var sizeBinding: Binding<Double> {
        Binding(
            get: { placement?.sizeMM ?? 0 },
            set: { value in model.resizeOrnament(letterIndex: EditorModel.letterIndex, to: value) }
        )
    }

    private var rotationBinding: Binding<Double> {
        Binding(
            get: { placement?.rotationDegrees ?? 0 },
            set: { value in
                let current = placement?.rotationDegrees ?? 0
                model.rotateOrnament(letterIndex: EditorModel.letterIndex, by: value - current)
            }
        )
    }

    private var mirrorBinding: Binding<Bool> {
        Binding(
            get: { placement?.mirrored ?? false },
            set: { value in
                guard value != (placement?.mirrored ?? false) else { return }
                model.mirrorOrnament(letterIndex: EditorModel.letterIndex)
            }
        )
    }

    /// Ползунок параметра.
    private func slider(value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        HStack(spacing: 8) {
            Slider(value: value, in: range, step: step)
            Text(String(format: "%.1f", value.wrappedValue))
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Действия

    /// Назначает орнамент букве.
    private func assign(_ item: OrnamentItem) {
        importError = nil
        model.setOrnament(letterIndex: EditorModel.letterIndex, id: item.id)
    }

    /// Импортирует свой файл орнамента (SVG или PNG).
    private func importFile() {
        let panel = NSOpenPanel()
        panel.title = "Импорт орнамента"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.svg, .png]

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let item = try model.ornamentLibrary.importFile(at: url)
            importError = nil
            model.setOrnament(letterIndex: EditorModel.letterIndex, id: item.id)
        } catch {
            importError = "Не удалось импортировать орнамент: \(error.localizedDescription)"
        }
    }

    /// Русское название категории.
    static func categoryTitle(_ category: OrnamentCategory) -> String {
        switch category {
        case .animals: return "Животные"
        case .plants: return "Растения"
        case .space: return "Космос"
        case .transport: return "Транспорт"
        case .food: return "Еда"
        case .sport: return "Спорт"
        case .symbols: return "Символы"
        case .patterns: return "Узоры"
        }
    }
}
