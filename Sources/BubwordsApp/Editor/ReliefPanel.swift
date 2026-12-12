import SwiftUI
import BubwordsCore

/// Панель рельефа: режим, глубина, смягчение и отступ от края буквы.
///
/// Рельеф наносится только там, где орнамент накрывает букву: если орнамент
/// выходит за её край, рельеф обрывается по краю буквы.
struct ReliefPanel: View {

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

                if model.project.ornamentIDs[EditorModel.letterIndex] == nil {
                    Text("Орнамент не назначен — рельеф наносить не на что.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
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
