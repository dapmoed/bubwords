import SwiftUI
import RealityKit
import BubwordsCore

/// Трёхмерное превью слова на столе принтера.
///
/// Сцена: стол 256×256 мм с сеткой, тело слова из нормалей с матовым
/// жёлтым материалом и камера, которой можно вращать мышью.
///
/// Рендер идёт через RealityKit: на macOS 27 SceneKit не рисует геометрию,
/// поэтому превью собрано на RealityKit.
struct Preview3DView: View {

    /// Сетка слова (nil — превью ещё не собрано).
    let mesh: TriangleMesh?

    /// Вид сверху вместо трёхмерного.
    @Binding var topDown: Bool

    /// Сцена превью.
    @StateObject private var scene = PreviewScene()

    var body: some View {
        RealityView { content in
            content.add(scene.root)
        } update: { _ in
            scene.setMesh(mesh)
            scene.setTopDown(topDown)
        }
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    scene.drag(translation: value.translation, start: value.startLocation)
                }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { value in
                    scene.pinch(magnification: Float(value.magnification), start: value.startLocation)
                }
        )
        .overlay(alignment: .bottomTrailing) {
            controls
        }
        .onAppear {
            scene.setMesh(mesh)
            scene.setTopDown(topDown)
        }
    }

    /// Кнопки управления видом.
    private var controls: some View {
        HStack(spacing: 8) {
            Button {
                topDown.toggle()
            } label: {
                Label(
                    topDown ? "Вид 3D" : "Сверху",
                    systemImage: topDown ? "cube" : "square.grid.3x3"
                )
                .labelStyle(.iconOnly)
            }
            .help("Переключить вид превью")

            Button {
                scene.resetView()
            } label: {
                Label("Сбросить вид", systemImage: "arrow.counterclockwise")
                    .labelStyle(.iconOnly)
            }
            .help("Вернуть исходный вид камеры")
        }
        .buttonStyle(.bordered)
        .padding(10)
    }
}
