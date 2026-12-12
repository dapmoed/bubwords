import SwiftUI
import BubwordsCore

/// Список букв слова с орнаментами.
struct LettersPanel: View {

    /// Модель редактора.
    @Bindable var model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Буквы")
                    .font(.headline)
                Spacer()
                Text("\(letters.count)")
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            if letters.isEmpty {
                Text("Введите слово — буквы появятся здесь.")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                Spacer()
            } else {
                List {
                    ForEach(letters, id: \.index) { letter in
                        row(for: letter)
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    /// Строка буквы: символ, орнамент и меню выбора.
    private func row(for letter: LetterRow) -> some View {
        HStack(spacing: 10) {
            Text(String(letter.character))
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 26, alignment: .leading)

            if let identifier = model.project.ornamentIDs[letter.index] {
                OrnamentThumbnail(shape: model.ornamentShape(for: letter.index))
                    .frame(width: 26, height: 26)
                    .help(name(for: identifier))
                Text(name(for: identifier))
                    .lineLimit(1)
            } else {
                Text("без орнамента")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Menu {
                ForEach(OrnamentCategory.allCases, id: \.self) { category in
                    let items = model.ornamentLibrary.items(in: category)
                    if !items.isEmpty {
                        Section(categoryTitle(category)) {
                            ForEach(items) { item in
                                Button(item.name) {
                                    assign(item.id, to: letter.index)
                                }
                            }
                        }
                    }
                }
                Divider()
                Button("Убрать орнамент") {
                    remove(letter.index)
                }
                .disabled(model.project.ornamentIDs[letter.index] == nil)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 22)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectedLetterIndex = letter.index
        }
        .listRowBackground(
            model.selectedLetterIndex == letter.index
                ? Color.accentColor.opacity(0.18)
                : Color.clear
        )
    }

    // MARK: - Данные

    /// Буквы слова (пробелы пропускаются, индексы сохраняются).
    private var letters: [LetterRow] {
        model.project.text.enumerated()
            .filter { !$0.element.isWhitespace }
            .map { LetterRow(index: $0.offset, character: $0.element) }
    }

    /// Название орнамента.
    private func name(for identifier: String) -> String {
        model.ornamentLibrary.item(id: identifier)?.name ?? identifier
    }

    /// Название категории орнаментов.
    private func categoryTitle(_ category: OrnamentCategory) -> String {
        OrnamentBrowser.categoryTitle(category)
    }

    /// Назначает орнамент букве.
    private func assign(_ identifier: String, to index: Int) {
        model.setOrnament(letterIndex: index, id: identifier)
    }

    /// Убирает орнамент с буквы.
    private func remove(_ index: Int) {
        model.removeOrnament(letterIndex: index)
    }

    /// Буква слова с её индексом в исходном тексте.
    struct LetterRow {
        let index: Int
        let character: Character
    }
}

/// Миниатюра орнамента: его контуры, нарисованные как фигура.
struct OrnamentThumbnail: View {

    /// Форма орнамента (nil — орнамента нет).
    let shape: OrnamentShape?

    var body: some View {
        Canvas { context, size in
            guard let shape, !shape.contours.isEmpty else { return }

            let bounds = shape.bounds
            let width = max(bounds.width, 0.001)
            let height = max(bounds.height, 0.001)
            let scale = min(size.width / width, size.height / height)
            let offsetX = (size.width - width * scale) / 2
            let offsetY = (size.height - height * scale) / 2

            func point(_ vector: Vec2) -> CGPoint {
                CGPoint(
                    x: offsetX + (vector.x - bounds.min.x) * scale,
                    y: size.height - offsetY - (vector.y - bounds.min.y) * scale
                )
            }

            // Дырки орнамента (например, у кольца) вырезаются правилом
            // нечётности, поэтому контуры собираются в один путь.
            var path = Path()
            for contour in shape.contours where contour.count >= 2 {
                path.move(to: point(contour[0]))
                for vertex in contour.dropFirst() {
                    path.addLine(to: point(vertex))
                }
                path.closeSubpath()
            }
            context.fill(path, with: .color(Color.orange), style: FillStyle(eoFill: true))        }
        .background(Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
