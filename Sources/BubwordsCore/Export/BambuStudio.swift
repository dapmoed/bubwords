import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Ошибки работы с Bambu Studio.
public enum BambuStudioError: Error, LocalizedError {
    /// Приложение Bambu Studio не найдено.
    case notInstalled
    /// Не удалось запустить Bambu Studio.
    case launchFailed(String)
    /// CLI завершился с ненулевым кодом.
    case failed(status: Int32, output: String)
    /// CLI не ответил за отведённое время.
    case timedOut(seconds: Double)

    public var errorDescription: String? {
        switch self {
        case .notInstalled:
            return "Bambu Studio не установлен (/Applications/BambuStudio.app не найден)."
        case .launchFailed(let detail):
            return "Не удалось запустить Bambu Studio: \(detail)"
        case .failed(let status, let output):
            return "Bambu Studio завершился с кодом \(status): \(output)"
        case .timedOut(let seconds):
            return "Bambu Studio не ответил за \(Int(seconds)) с."
        }
    }
}

/// Помощник по Bambu Studio: открыть файл в приложении или получить о нём данные через CLI.
public enum BambuStudio {
    /// Путь к приложению Bambu Studio.
    public static let applicationPath = "/Applications/BambuStudio.app"

    /// Путь к CLI-исполняемому файлу внутри приложения.
    public static var commandLinePath: String {
        (applicationPath as NSString).appendingPathComponent("Contents/MacOS/BambuStudio")
    }

    /// Установлено ли приложение Bambu Studio.
    public static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: applicationPath)
    }

    /// Открывает файл в Bambu Studio.
    public static func open(_ url: URL) throws {
        #if canImport(AppKit)
        guard NSWorkspace.shared.open(url) else {
            throw BambuStudioError.launchFailed("не удалось открыть \(url.lastPathComponent)")
        }
        #else
        throw BambuStudioError.notInstalled
        #endif
    }

    /// Возвращает сведения о модели через CLI Bambu Studio (`--info`).
    ///
    /// CLI пишет `result.json` в текущий рабочий каталог, поэтому процесс запускается
    /// в отдельной временной папке — рабочий каталог приложения остаётся чистым.
    public static func inspect(_ url: URL) throws -> String {
        try runCLI(arguments: [url.path, "--info"], timeout: 120)
    }

    /// Запускает CLI Bambu Studio во временном каталоге и возвращает вывод.
    ///
    /// - Parameters:
    ///   - arguments: аргументы CLI (путь к файлу передаётся первым).
    ///   - timeout: предельное время ожидания, секунды.
    static func runCLI(arguments: [String], timeout: Double) throws -> String {
        guard isInstalled else { throw BambuStudioError.notInstalled }

        let workingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("bubwords-bambu-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workingDirectory) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: commandLinePath)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        do {
            try process.run()
        } catch {
            throw BambuStudioError.launchFailed(error.localizedDescription)
        }

        // Читаем вывод параллельно с ожиданием завершения, чтобы не зависнуть на полном буфере.
        let outputData = NSMutableData()
        let errorData = NSMutableData()
        let group = DispatchGroup()
        let lock = NSLock()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            lock.lock()
            outputData.append(data)
            lock.unlock()
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            lock.lock()
            errorData.append(data)
            lock.unlock()
            group.leave()
        }

        let deadline = DispatchTime.now() + timeout
        let waitResult = group.wait(timeout: deadline)
        if waitResult == .timedOut {
            process.terminate()
            _ = group.wait(timeout: .now() + 5)
            throw BambuStudioError.timedOut(seconds: timeout)
        }

        process.waitUntilExit()

        let standardOutput = String(decoding: outputData as Data, as: UTF8.self)
        let standardError = String(decoding: errorData as Data, as: UTF8.self)
        let combined = ([standardOutput, standardError])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        guard process.terminationStatus == 0 else {
            throw BambuStudioError.failed(status: process.terminationStatus, output: combined)
        }

        return combined
    }
}
