import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BubwordsCore

/// Браузер библиотеки орнаментов: сетка миниатюр, фильтр по категориям и
/// импорт своих файлов (SVG, PNG).
///
/// Миниатюры рисуются из контуров `OrnamentShape` — без растеризации.
struct OrnamentBrowser: View {

    /// Модель редактора.
    @Bindable var model: EditorModel

    /// Выбранная категория (nil — все сразу).
    @State private var category: OrnamentCategory?

    /// Текст последней ошибки импорта.
    @State private var importError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Орнаменты")
                    .font(.headline)
                Spacer()
                Button("Импорт…") {
                    importFile()
                }
                .help("Добавить свой орнамент (SVG или PNG)")
            }

            Picker("Категория", selection: $category) {
                Text("Все").tag(OrnamentCategory?.none)
                ForEach(OrnamentCategory.allCases, id: \.self) { value in
                    Text(OrnamentBrowser.categoryTitle(value)).tag(Optional(value))
                }
            }
            .labelsHidden()

            if let importError {
                Text(importError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 64), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(items) { item in
                        thumbnail(for: item)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(12)
    }

    /// Миниатюра орнамента: нажатие назначает его выбранной букве.
    private func thumbnail(for item: OrnamentItem) -> some View {
        Button {
            assign(item)
        } label: {
            VStack(spacing: 4) {
                OrnamentThumbnail(shape: shape(for: item))
                    .frame(height: 44)
                Text(item.name)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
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

    // MARK: - Действия

    /// Назначает орнамент выбранной букве.
    private func assign(_ item: OrnamentItem) {
        guard let index = model.selectedLetterIndex else {
            importError = "Сначала выберите букву."
            return
        }
        importError = nil
        model.setOrnament(letterIndex: index, id: item.id)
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
            if let index = model.selectedLetterIndex {
                model.setOrnament(letterIndex: index, id: item.id)
            }
        } catch {
            importError = "Не удалось импортировать орнамент: \(error.localizedDescription)"
        }
    }
}
