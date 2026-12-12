import Foundation

/// Планировщик фоновых сборок: задержка после последнего изменения и отмена
/// предыдущей сборки.
///
/// Сценарий работы редактора: пользователь тянет ползунок — изменения
/// приходят десятками в секунду. Каждое изменение ставит сборку в очередь с
/// задержкой (по умолчанию 150 мс), а предыдущая сборка отменяется: её
/// результат уже не нужен и публиковать его нельзя.
///
/// Класс, а не актор: планирование должно вызываться синхронно из кода
/// главного актора, а состояние (текущая задача) защищено замком.
public final class BuildScheduler<Output: Sendable>: @unchecked Sendable {

    /// Операция сборки.
    public typealias Operation = @Sendable () async -> Output

    /// Задержка перед сборкой.
    public let debounce: Duration

    private let lock = NSLock()
    private var pending: Task<Output?, Never>?

    /// - Parameter debounce: задержка после последнего изменения.
    public init(debounce: Duration = .milliseconds(150)) {
        self.debounce = debounce
    }

    /// Отменяет предыдущую сборку и запускает новую с задержкой.
    ///
    /// - Parameter operation: сборка; выполняется после паузы, если задача
    ///   ещё не отменена.
    /// - Returns: задача, значение которой — результат сборки либо `nil`,
    ///   если сборка была отменена (устарела).
    public func schedule(_ operation: @escaping Operation) -> Task<Output?, Never> {
        lock.lock()
        pending?.cancel()
        let task = Task<Output?, Never> { [debounce] in
            try? await Task.sleep(for: debounce)
            if Task.isCancelled { return nil }

            let value = await operation()
            if Task.isCancelled { return nil }
            return value
        }
        pending = task
        lock.unlock()
        return task
    }

    /// Отменить текущую сборку.
    public func cancel() {
        lock.lock()
        pending?.cancel()
        pending = nil
        lock.unlock()
    }
}
