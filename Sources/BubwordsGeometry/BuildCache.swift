import Foundation
import BubwordsCore

/// Кэш собранных тел букв.
///
/// Сборка буквы стоит секунды (уровневое множество), поэтому тело каждой
/// буквы запоминается по ключу, в который входят все параметры, влияющие на
/// геометрию буквы: символ, шрифт, форма, орнамент, рельеф, качество сборки
/// и положение буквы на столе.
///
/// Кэш — актор: сборка тела выполняется внутри его изоляции, поэтому две
/// одновременные сборки не пересекаются по состоянию.
///
/// ## Отклонение от задания
///
/// В задании метод объявлен как `body(key:build:)` с замыканием
/// `() throws -> TriangleMesh`. Такое замыкание нельзя передать в актор:
/// Swift 6 требует, чтобы значение, переходящее через границу изоляции,
/// было `Sendable`. Поэтому замыкание помечено `@Sendable`, а вызов метода
/// у актора асинхронный (`try await cache.body(...)`).
///
/// Для синхронного пути (`buildWord` — синхронная функция) есть второй,
/// не изолированный актором метод `bodySync(key:build:)`: он не пересекает
/// границу изоляции, поэтому замыкание может быть обычным.
public actor BuildCache {

    /// Статистика кэша: число попаданий и число выполненных сборок.
    public struct Statistics: Sendable, Equatable {
        /// Сколько раз тело нашлось в кэше.
        public let hits: Int
        /// Сколько раз тело пришлось собрать заново.
        public let builds: Int

        public init(hits: Int, builds: Int) {
            self.hits = hits
            self.builds = builds
        }
    }

    /// Хранилище тел: словарь под замком.
    ///
    /// `@unchecked Sendable` — обоснованно: всё состояние защищено одним
    /// `NSLock`, наружу отдаются только копии значений.
    private final class Storage: @unchecked Sendable {
        private let lock = NSLock()
        private var meshes: [String: TriangleMesh] = [:]
        private var order: [String] = []
        private var hits = 0
        private var builds = 0

        /// Предел числа тел в кэше: иначе долгая сессия правки съела бы память.
        private let limit = 64

        func value(for key: String) -> TriangleMesh? {
            lock.lock()
            defer { lock.unlock() }
            return meshes[key]
        }

        func store(_ mesh: TriangleMesh, for key: String) {
            lock.lock()
            defer { lock.unlock() }
            if meshes.index(forKey: key) == nil {
                order.append(key)
            }
            meshes[key] = mesh

            // Самое старое тело вытесняется, когда кэш переполнен.
            while order.count > limit {
                let oldest = order.removeFirst()
                meshes.removeValue(forKey: oldest)
            }
        }

        func countHit() {
            lock.lock()
            defer { lock.unlock() }
            hits += 1
        }

        func countBuild() {
            lock.lock()
            defer { lock.unlock() }
            builds += 1
        }

        func statistics() -> Statistics {
            lock.lock()
            defer { lock.unlock() }
            return Statistics(hits: hits, builds: builds)
        }

        func removeAll() {
            lock.lock()
            defer { lock.unlock() }
            meshes.removeAll()
            order.removeAll()
            hits = 0
            builds = 0
        }
    }

    /// Хранилище тел.
    private let storage = Storage()

    public init() {}

    /// Тело по ключу.
    ///
    /// При промахе тело собирается и запоминается. Сборка выполняется внутри
    /// изоляции актора, поэтому одновременные вызовы не мешают друг другу.
    ///
    /// - Parameters:
    ///   - key: ключ тела (состав параметров буквы);
    ///   - build: сборка тела, если в кэше его нет.
    public func body(key: String, build: @Sendable () throws -> TriangleMesh) throws -> TriangleMesh {
        if let cached = storage.value(for: key) {
            storage.countHit()
            return cached
        }

        let mesh = try build()
        storage.store(mesh, for: key)
        storage.countBuild()
        return mesh
    }

    /// Синхронный вариант `body`: без границы изоляции актора.
    ///
    /// Используется из синхронной сборки слова (`buildWord`): замыкание
    /// собирает тело буквы в том же потоке, в котором вызвана сборка.
    ///
    /// - Parameters:
    ///   - key: ключ тела (состав параметров буквы);
    ///   - build: сборка тела, если в кэше его нет.
    public nonisolated func bodySync(key: String, build: () throws -> TriangleMesh) throws -> TriangleMesh {
        if let cached = storage.value(for: key) {
            storage.countHit()
            return cached
        }

        let mesh = try build()
        storage.store(mesh, for: key)
        storage.countBuild()
        return mesh
    }

    /// Статистика кэша: попадания и выполненные сборки.
    public func statistics() -> Statistics {
        storage.statistics()
    }

    /// Очистить кэш.
    public func reset() {
        storage.removeAll()
    }
}
