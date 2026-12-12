import Foundation
import CoreText

/// Ссылка на шрифт: PostScript-имя и, необязательно, путь к файлу шрифта.
public struct FontRef: Codable, Hashable, Sendable {
    public var postScriptName: String
    public var fileURL: URL?

    public init(postScriptName: String, fileURL: URL? = nil) {
        self.postScriptName = postScriptName
        self.fileURL = fileURL
    }
}

/// Ошибки работы со шрифтами.
public enum FontError: Error, Equatable {
    case fontNotFound(String)
    case glyphUnavailable(Character)
}

/// Регистрирует файл шрифта в текущем процессе и возвращает ссылку на него.
///
/// Код 105 (`alreadyRegistered`) считается успехом: шрифт уже доступен системе,
/// и контуры всё равно будут взяты из указанного файла.
public func registerFont(at url: URL) throws -> FontRef {
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw FontError.fontNotFound(url.lastPathComponent)
    }

    var unmanagedError: Unmanaged<CFError>?
    let status = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &unmanagedError)

    if let error = unmanagedError?.takeRetainedValue() {
        // 105 (kCTFontManagerErrorAlreadyRegistered) — шрифт уже доступен,
        // это не ошибка: контуры всё равно берутся из указанного файла.
        guard CFErrorGetCode(error) == 105 else {
            throw FontError.fontNotFound(url.lastPathComponent)
        }
    } else if !status {
        throw FontError.fontNotFound(url.lastPathComponent)
    }

    let names = postScriptNames(inFileAt: url)
    guard let name = names.first else {
        throw FontError.fontNotFound(url.lastPathComponent)
    }

    return FontRef(postScriptName: name, fileURL: url)
}

/// PostScript-имена всех начертаний, найденных в файле шрифта.
func postScriptNames(inFileAt url: URL) -> [String] {
    guard let array = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) else { return [] }
    let count = CFArrayGetCount(array)
    var names: [String] = []
    for index in 0..<count {
        guard let value = CFArrayGetValueAtIndex(array, index) else { continue }
        let descriptor = unsafeBitCast(value, to: CTFontDescriptor.self)
        let font = CTFontCreateWithFontDescriptor(descriptor, 1000, nil)
        guard let name = CTFontCopyPostScriptName(font) as String? else { continue }
        if !names.contains(name) {
            names.append(name)
        }
    }
    return names
}
