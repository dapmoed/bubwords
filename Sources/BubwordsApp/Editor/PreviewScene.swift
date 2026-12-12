import RealityKit
import AppKit
import Foundation
import BubwordsCore

/// Сцена трёхмерного превью: стол принтера, сетка, тело слова, свет и камера.
///
/// Сцена живёт в RealityKit: на macOS 27 SceneKit не рисует геометрию,
/// поэтому превью собрано на RealityKit.
///
/// Единицы сцены — миллиметры, как и во всём проекте: ось Y вверх,
/// стол лежит в плоскости Y = 0, тело слова стоит на столе.
@MainActor
final class PreviewScene: ObservableObject {

    /// Корень сцены: его содержимое RealityKit рисует в окне.
    let root = Entity()

    /// Камера сцены.
    private let camera = Entity()

    /// Узел, в котором живёт тело слова.
    private let wordAnchor = Entity()

    /// Тело слова (nil — превью ещё не собрано).
    private var wordEntity: ModelEntity?

    /// Азимут камеры, радианы.
    private var azimuth: Float = 0.85

    /// Высота камеры над столом, радианы.
    private var elevation: Float = 0.55

    /// Расстояние от камеры до цели, мм.
    private var distance: Float = 420

    /// Точка, вокруг которой вращается камера.
    private var target = SIMD3<Float>(0, 11, 0)

    /// Отпечаток показанной сетки: пересборка только при изменении.
    private var fingerprint: Int?

    /// Режим «вид сверху».
    private var topDown = false

    /// Параметры камеры до включения режима «сверху».
    private var savedOrbit: (azimuth: Float, elevation: Float, distance: Float)?

    /// Смещение указателя в начале текущего перетаскивания.
    private var dragOrigin = CGSize.zero

    /// Начало текущего перетаскивания (для сброса при новом жесте).
    private var dragStart = CGPoint.zero

    /// Начало текущего щипка (для сброса при новом жесте).
    private var pinchStart = CGPoint.zero

    /// Расстояние камеры в начале текущего щипка.
    private var pinchBaseDistance: Float = 420

    init() {
        camera.components.set(
            PerspectiveCameraComponent(near: 1, far: 6000, fieldOfViewInDegrees: 40)
        )
        root.addChild(camera)

        // Основной свет — сверху справа.
        let key = Entity()
        key.components.set(DirectionalLightComponent())
        key.look(at: .zero, from: SIMD3(300, 500, 300), relativeTo: nil)
        root.addChild(key)

        // Заполняющий свет — с противоположной стороны, мягче.
        let fill = Entity()
        var fillLight = DirectionalLightComponent()
        fillLight.intensity = 400
        fill.components.set(fillLight)
        fill.look(at: .zero, from: SIMD3(-400, 200, -250), relativeTo: nil)
        root.addChild(fill)

        // Стол 256 × 256 мм.
        if let floor = makeFloorMesh() {
            let entity = ModelEntity(
                mesh: floor,
                materials: [SimpleMaterial(color: NSColor(calibratedWhite: 0.16, alpha: 1), isMetallic: false)]
            )
            root.addChild(entity)
        }

        // Сетка стола: линии через каждые 10 мм.
        if let grid = makeGridMesh() {
            let entity = ModelEntity(
                mesh: grid,
                materials: [SimpleMaterial(color: NSColor(calibratedWhite: 0.42, alpha: 1), isMetallic: false)]
            )
            root.addChild(entity)
        }

        root.addChild(wordAnchor)
        updateCamera()
    }

    // MARK: - Содержимое сцены

    /// Показывает новое тело слова.
    ///
    /// - Parameters:
    ///   - mesh: сетка тела (nil — убрать тело из сцены).
    func setMesh(_ mesh: TriangleMesh?) {
        guard let mesh else {
            wordAnchor.children.removeAll()
            wordEntity = nil
            fingerprint = nil
            return
        }

        let stamp = Self.fingerprint(of: mesh)
        guard stamp != fingerprint else { return }
        fingerprint = stamp

        guard let resource = makeWordMesh(from: mesh) else { return }

        var material = SimpleMaterial(
            color: NSColor(calibratedRed: 0.96, green: 0.78, blue: 0.16, alpha: 1),
            isMetallic: false
        )
        // Тело двустороннее: так видно, даже если порядок обхода граней
        // в RealityKit трактуется наоборот.
        material.faceCulling = SimpleMaterial.FaceCulling.none

        let entity = ModelEntity(mesh: resource, materials: [material])
        wordAnchor.children.removeAll()
        wordAnchor.addChild(entity)
        wordEntity = entity

        // Камера смотрит на центр тела.
        let bounds = meshBounds(mesh)
        target = SIMD3(
            Float((bounds.min.x + bounds.max.x) / 2),
            Float((bounds.min.z + bounds.max.z) / 2),
            Float(-(bounds.min.y + bounds.max.y) / 2)
        )
        if !topDown {
            distance = max(260, Float(max(bounds.max.x - bounds.min.x, bounds.max.y - bounds.min.y)) * 1.7)
        }
        updateCamera()
    }

    /// Включает или выключает вид сверху.
    func setTopDown(_ enabled: Bool) {
        guard enabled != topDown else { return }
        topDown = enabled

        if enabled {
            savedOrbit = (azimuth, elevation, distance)
            azimuth = 0
            elevation = 1.45
            distance = 900
            camera.components.set(
                PerspectiveCameraComponent(near: 1, far: 6000, fieldOfViewInDegrees: 26)
            )
        } else {
            if let saved = savedOrbit {
                azimuth = saved.azimuth
                elevation = saved.elevation
                distance = saved.distance
            }
            camera.components.set(
                PerspectiveCameraComponent(near: 1, far: 6000, fieldOfViewInDegrees: 40)
            )
        }
        updateCamera()
    }

    // MARK: - Управление камерой

    /// Вращение камеры вокруг цели.
    ///
    /// - Parameters:
    ///   - translation: смещение от начала жеста;
    ///   - start: точка, где жест начался (для сброса при новом жесте).
    func drag(translation: CGSize, start: CGPoint) {
        if start != dragStart {
            dragStart = start
            dragOrigin = .zero
        }
        let delta = CGSize(
            width: translation.width - dragOrigin.width,
            height: translation.height - dragOrigin.height
        )
        dragOrigin = translation

        azimuth += Float(delta.width) * 0.008
        elevation = min(max(elevation + Float(delta.height) * 0.008, 0.05), 1.45)
        updateCamera()
    }

    /// Начало щипка.
    func beginPinch(at start: CGPoint) {
        pinchStart = start
        pinchBaseDistance = distance
    }

    /// Масштабирование камеры.
    func pinch(magnification: Float, start: CGPoint) {
        if start != pinchStart {
            beginPinch(at: start)
        }
        distance = min(max(pinchBaseDistance / max(magnification, 0.01), 120), 2000)
        updateCamera()
    }

    /// Возвращает исходный вид.
    func resetView() {
        azimuth = 0.85
        elevation = 0.55
        distance = 420
        target = SIMD3(0, 11, 0)
        updateCamera()
    }

    /// Ставит камеру вокруг цели.
    private func updateCamera() {
        let cosElevation = cos(elevation)
        let offset = SIMD3(
            distance * cosElevation * sin(azimuth),
            distance * sin(elevation),
            distance * cosElevation * cos(azimuth)
        )
        let position = target + offset
        camera.position = position
        camera.look(at: target, from: position, relativeTo: nil)
    }

    // MARK: - Геометрия

    /// Тело слова из сетки с нормалями.
    private func makeWordMesh(from mesh: TriangleMesh) -> MeshResource? {
        let result = vertexNormals(mesh)
        guard !result.positions.isEmpty, !result.indices.isEmpty else { return nil }

        let positions = result.positions.map { vector -> SIMD3<Float> in
            SIMD3(Float(vector.x), Float(vector.z), Float(-vector.y))
        }
        let normals = result.normals.map { vector -> SIMD3<Float> in
            SIMD3(Float(vector.x), Float(vector.z), Float(-vector.y))
        }

        var descriptor = MeshDescriptor(name: "word")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(result.indices)

        return try? MeshResource.generate(from: [descriptor])
    }

    /// Плоскость стола.
    private func makeFloorMesh() -> MeshResource? {
        let half: Float = 128
        let positions: [SIMD3<Float>] = [
            SIMD3(-half, 0, -half),
            SIMD3(half, 0, -half),
            SIMD3(half, 0, half),
            SIMD3(-half, 0, half)
        ]
        let normals = [SIMD3<Float>] (repeating: SIMD3(0, 1, 0), count: 4)
        let indices: [UInt32] = [0, 2, 1, 0, 3, 2]

        var descriptor = MeshDescriptor(name: "floor")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)

        return try? MeshResource.generate(from: [descriptor])
    }

    /// Сетка стола: линии через каждые 10 мм, собранные в одну сетку.
    private func makeGridMesh() -> MeshResource? {
        let half: Float = 128
        let step: Float = 10
        let width: Float = 0.5
        let height: Float = 0.05

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []

        func addQuad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>) {
            let base = UInt32(positions.count)
            positions.append(contentsOf: [a, b, c, d])
            normals.append(contentsOf: [SIMD3(0, 1, 0), SIMD3(0, 1, 0), SIMD3(0, 1, 0), SIMD3(0, 1, 0)])
            indices.append(contentsOf: [base, base + 2, base + 1, base, base + 3, base + 2])
        }

        var value = -half
        while value <= half + 0.001 {
            // Линия вдоль X.
            addQuad(
                SIMD3(-half, height, value - width),
                SIMD3(half, height, value - width),
                SIMD3(half, height, value + width),
                SIMD3(-half, height, value + width)
            )
            // Линия вдоль Z.
            addQuad(
                SIMD3(value - width, height, -half),
                SIMD3(value + width, height, -half),
                SIMD3(value + width, height, half),
                SIMD3(value - width, height, half)
            )
            value += step
        }

        var descriptor = MeshDescriptor(name: "grid")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)

        return try? MeshResource.generate(from: [descriptor])
    }

    // MARK: - Служебное

    /// Габариты сетки.
    private func meshBounds(_ mesh: TriangleMesh) -> (min: Vec3, max: Vec3) {
        var minimum = Vec3(x: .infinity, y: .infinity, z: .infinity)
        var maximum = Vec3(x: -.infinity, y: -.infinity, z: -.infinity)
        for vertex in mesh.vertices {
            minimum.x = min(minimum.x, vertex.x)
            minimum.y = min(minimum.y, vertex.y)
            minimum.z = min(minimum.z, vertex.z)
            maximum.x = max(maximum.x, vertex.x)
            maximum.y = max(maximum.y, vertex.y)
            maximum.z = max(maximum.z, vertex.z)
        }
        return (min: minimum, max: maximum)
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
