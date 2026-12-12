import SwiftUI
import AppKit
import SceneKit
import BubwordsCore

/// Трёхмерное превью слова на столе принтера.
///
/// Сцена: стол 256×256 мм с сеткой, тело слова из `vertexNormals` с матовым
/// жёлтым материалом и камера, которой можно вращать мышью.
struct Preview3DView: NSViewRepresentable {

    /// Сетка слова (nil — превью ещё не собрано).
    let mesh: TriangleMesh?

    /// Вид сверху вместо трёхмерного.
    var topDown: Bool = false

    /// Имя узла с телом слова.
    private static let wordNodeName = "word"

    /// Имя узла с камерой.
    private static let cameraNodeName = "camera"

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = NSColor(calibratedWhite: 0.10, alpha: 1)
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = true
        view.preferredFramesPerSecond = 60
        view.scene = makeScene()
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        guard let scene = nsView.scene else { return }

        let wordNode = scene.rootNode.childNode(withName: Self.wordNodeName, recursively: false)
        if let mesh {
            let fingerprint = Self.fingerprint(of: mesh)
            if context.coordinator.fingerprint != fingerprint {
                wordNode?.geometry = Self.makeGeometry(from: mesh)
                context.coordinator.fingerprint = fingerprint
            }
        } else if context.coordinator.fingerprint != nil {
            wordNode?.geometry = nil
            context.coordinator.fingerprint = nil
        }

        if let cameraNode = scene.rootNode.childNode(withName: Self.cameraNodeName, recursively: false) {
            applyCamera(to: cameraNode, topDown: topDown)
        }
    }

    // MARK: - Сцена

    /// Собирает сцену: стол, сетка, тело, свет и камера.
    private func makeScene() -> SCNScene {
        let scene = SCNScene()

        // Стол 256 × 256 мм.
        let floor = SCNPlane(width: 256, height: 256)
        let floorMaterial = SCNMaterial()
        floorMaterial.diffuse.contents = NSColor(calibratedWhite: 0.22, alpha: 1)
        floorMaterial.lightingModel = .physicallyBased
        floorMaterial.roughness.contents = NSNumber(value: 0.95)
        floor.materials = [floorMaterial]
        let floorNode = SCNNode(geometry: floor)
        floorNode.position = SCNVector3(0, 0, 0)
        floorNode.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        scene.rootNode.addChildNode(floorNode)

        // Сетка стола: линии через каждые 10 мм.
        let gridNode = SCNNode(geometry: makeGridGeometry(plateSizeMM: 256, stepMM: 10))
        scene.rootNode.addChildNode(gridNode)

        // Тело слова.
        let wordNode = SCNNode()
        wordNode.name = Self.wordNodeName
        scene.rootNode.addChildNode(wordNode)

        // Свет.
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 420
        ambient.color = NSColor(calibratedWhite: 0.95, alpha: 1)
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let key = SCNLight()
        key.type = .directional
        key.intensity = 900
        key.castsShadow = true
        key.shadowMode = .deferred
        key.shadowRadius = 12
        key.shadowSampleCount = 16
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.eulerAngles = SCNVector3(-Float.pi / 3.2, Float.pi / 4, 0)
        scene.rootNode.addChildNode(keyNode)

        // Камера.
        let camera = SCNCamera()
        camera.fieldOfView = 40
        camera.wantsHDR = true
        camera.bloomIntensity = 0.1
        let cameraNode = SCNNode()
        cameraNode.name = Self.cameraNodeName
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
        applyCamera(to: cameraNode, topDown: topDown)

        return scene
    }

    /// Ставит камеру: трёхмерный вид или вид сверху.
    private func applyCamera(to node: SCNNode, topDown: Bool) {
        guard let camera = node.camera else { return }

        if topDown {
            camera.usesOrthographicProjection = true
            camera.orthographicScale = 300
            node.position = SCNVector3(0, 500, 0)
            node.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        } else {
            camera.usesOrthographicProjection = false
            camera.fieldOfView = 40
            node.position = SCNVector3(180, 160, 240)
            node.look(at: SCNVector3(0, 0, 0))
        }
    }

    // MARK: - Геометрия

    /// Геометрия тела слова из сетки с нормалями.
    private static func makeGeometry(from mesh: TriangleMesh) -> SCNGeometry? {
        let result = vertexNormals(mesh)
        guard !result.positions.isEmpty, !result.indices.isEmpty else { return nil }

        let positions = result.positions.map { vector -> SCNVector3 in
            SCNVector3(Float(vector.x), Float(vector.z), Float(-vector.y))
        }
        let normals = result.normals.map { vector -> SCNVector3 in
            SCNVector3(Float(vector.x), Float(vector.z), Float(-vector.y))
        }

        let vertexSource = SCNGeometrySource(vertices: positions)
        let normalSource = SCNGeometrySource(normals: normals)
        let element = SCNGeometryElement(
            indices: result.indices.map { Int($0) },
            primitiveType: .triangles
        )

        let geometry = SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
        geometry.materials = [makeWordMaterial()]
        return geometry
    }

    /// Матовый жёлтый материал — как на образце.
    private static func makeWordMaterial() -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = NSColor(calibratedRed: 0.96, green: 0.78, blue: 0.16, alpha: 1)
        material.roughness.contents = NSNumber(value: 0.85)
        material.metalness.contents = NSNumber(value: 0.0)
        return material
    }

    /// Сетка стола: линии через каждые `stepMM` миллиметров.
    private func makeGridGeometry(plateSizeMM: Double, stepMM: Double) -> SCNGeometry {
        let half = plateSizeMM / 2
        var positions: [SCNVector3] = []
        var position = SCNVector3Zero

        var value = -half
        while value <= half + 0.001 {
            // Линия вдоль X.
            position = SCNVector3(Float(-half), 0.05, Float(-value))
            positions.append(position)
            position = SCNVector3(Float(half), 0.05, Float(-value))
            positions.append(position)

            // Линия вдоль Z.
            position = SCNVector3(Float(value), 0.05, Float(-half))
            positions.append(position)
            position = SCNVector3(Float(value), 0.05, Float(half))
            positions.append(position)

            value += stepMM
        }

        let source = SCNGeometrySource(vertices: positions)
        let element = SCNGeometryElement(
            indices: Array(0..<positions.count),
            primitiveType: .line
        )

        let geometry = SCNGeometry(sources: [source], elements: [element])
        let material = SCNMaterial()
        material.diffuse.contents = NSColor(calibratedWhite: 0.45, alpha: 1)
        material.lightingModel = .constant
        geometry.materials = [material]
        return geometry
    }

    /// Данные между обновлениями сцены.
    final class Coordinator {
        /// Отпечаток последней показанной сетки.
        var fingerprint: Int?

        /// Нужно ли перестраивать геометрию.
        func needsGeometry(for mesh: TriangleMesh) -> Bool {
            fingerprint != Preview3DView.fingerprint(of: mesh)
        }
    }

    /// Отпечаток сетки: меняется вместе с геометрией.
    nonisolated static func fingerprint(of mesh: TriangleMesh) -> Int {
        var hash = mesh.vertices.count &* 31 &+ mesh.indices.count
        for index in stride(from: 0, to: mesh.indices.count, by: max(1, mesh.indices.count / 64)) {
            hash = hash &* 31 &+ Int(mesh.indices[index])
        }
        return hash
    }
}
