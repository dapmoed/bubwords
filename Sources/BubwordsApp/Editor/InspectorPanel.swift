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
