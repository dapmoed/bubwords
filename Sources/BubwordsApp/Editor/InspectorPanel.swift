import SwiftUI
import BubwordsCore

/// Панель параметров рельефа.
struct InspectorPanel: View {

    /// Модель редактора.
    @Bindable var model: EditorModel

    var body: some View {
        Form {
            Section("Рельеф") {
                Picker("Режим", selection: modeBinding) {
                    Text("Выпуклый").tag(ReliefSpec.Mode.emboss)
                    Text("Вдавленный").tag(ReliefSpec.Mode.deboss)
                }
                .pickerStyle(.segmented)

                LabeledContent("Глубина") {
                    slider(value: depthBinding, range: 0...8, step: 0.1)
                }
                LabeledContent("Смягчение") {
                    slider(value: softnessBinding, range: 0...4, step: 0.1)
                }
                LabeledContent("Отступ") {
                    slider(value: marginBinding, range: 0...15, step: 0.5)
                }
            }

            Section("Орнамент") {
                ornamentSection
            }

            Section("Печать") {
                LabeledContent("Стол", value: "256 × 256 мм")
                if let error = model.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if model.isBuilding {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Сборка…")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Орнамент

    /// Параметры орнамента выбранной буквы.
    @ViewBuilder
    private var ornamentSection: some View {
        if let index = model.selectedLetterIndex {
            let identifier = model.project.ornamentIDs[index]
            let placement = model.placement(for: index)

            LabeledContent("Буква", value: letterTitle(index))

            if let identifier, let placement {
                LabeledContent("Орнамент", value: ornamentName(identifier))

                LabeledContent("Размер") {
                    slider(value: sizeBinding(index: index), range: sizeRange(index: index), step: 0.5)
                }
                LabeledContent("Поворот") {
                    slider(value: rotationBinding(index: index), range: 0...360, step: 1)
                }
                Toggle("Зеркалить", isOn: mirrorBinding(index: index))

                Button("Убрать орнамент") {
                    model.removeOrnament(letterIndex: index)
                }
            } else {
                Text("Орнамент не назначен.")
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("Выберите букву, чтобы настроить орнамент.")
                .foregroundStyle(.secondary)
        }
    }

    /// Символ буквы по её индексу в исходном тексте.
    private func letterTitle(_ index: Int) -> String {
        let characters = Array(model.project.text)
        guard characters.indices.contains(index) else { return "—" }
        return String(characters[index])
    }

    /// Название орнамента по идентификатору.
    private func ornamentName(_ identifier: String) -> String {
        model.ornamentLibrary.item(id: identifier)?.name ?? identifier
    }

    /// Допустимый диапазон размера орнамента, мм.
    private func sizeRange(index: Int) -> ClosedRange<Double> {
        let height = model.letterHeight(for: index)
        guard height > 0 else { return 1...100 }
        return (height * OrnamentPlacementLimits.minSizeRatio)...(height * OrnamentPlacementLimits.maxSizeRatio)
    }

    /// Связь размера орнамента.
    private func sizeBinding(index: Int) -> Binding<Double> {
        Binding(
            get: { model.placement(for: index)?.sizeMM ?? 0 },
            set: { value in model.resizeOrnament(letterIndex: index, to: value) }
        )
    }

    /// Связь поворота орнамента.
    private func rotationBinding(index: Int) -> Binding<Double> {
        Binding(
            get: { model.placement(for: index)?.rotationDegrees ?? 0 },
            set: { value in
                let current = model.placement(for: index)?.rotationDegrees ?? 0
                model.rotateOrnament(letterIndex: index, by: value - current)
            }
        )
    }

    /// Связь зеркала орнамента.
    private func mirrorBinding(index: Int) -> Binding<Bool> {
        Binding(
            get: { model.placement(for: index)?.mirrored ?? false },
            set: { value in
                guard value != (model.placement(for: index)?.mirrored ?? false) else { return }
                model.mirrorOrnament(letterIndex: index)
            }
        )
    }

    // MARK: - Связи

    private var modeBinding: Binding<ReliefSpec.Mode> {
        Binding(
            get: { model.project.relief.mode },
            set: { value in model.update { $0.relief.mode = value } }
        )
    }

    private var depthBinding: Binding<Double> {
        Binding(
            get: { model.project.relief.depthMM },
            set: { value in model.update { $0.relief.depthMM = value } }
        )
    }

    private var softnessBinding: Binding<Double> {
        Binding(
            get: { model.project.relief.softnessMM },
            set: { value in model.update { $0.relief.softnessMM = value } }
        )
    }

    private var marginBinding: Binding<Double> {
        Binding(
            get: { model.project.relief.edgeMarginMM },
            set: { value in model.update { $0.relief.edgeMarginMM = value } }
        )
    }

    /// Ползунок параметра рельефа.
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
