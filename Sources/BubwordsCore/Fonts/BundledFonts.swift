import Foundation
import CoreText

/// Встроенные шрифты приложения.
///
/// Шрифт лежит в ресурсах пакета (`Resources/Fonts`) и регистрируется в
/// процессе при старте: после этого CoreText находит его по PostScript-имени,
/// а проект хранит только имя — путь внутри бандла меняется при каждой
/// установке, имя остаётся постоянным.
///
/// Основной шрифт — Comfortaa (SIL Open Font License 1.1): округлые
/// начертания с круглыми концами, кириллица входит в состав.
public enum BundledFonts {

    /// PostScript-имя основного начертания.
    public static let comfortaaBold = "Comfortaa-Bold"

    /// PostScript-имя второго начертания — чуть тоньше и спокойнее.
    public static let comfortaaSemiBold = "Comfortaa-SemiBold"

    /// Начертания встроенного шрифта: имя и название для интерфейса.
    public static let catalog: [(name: String, title: String)] = [
        (comfortaaBold, "Comfortaa Bold — пузырный"),
        (comfortaaSemiBold, "Comfortaa SemiBold — пузырный")
    ]

    /// Регистрирует встроенные шрифты в текущем процессе.
    ///
    /// Вызывается один раз при старте приложения и при старте CLI. Повторный
    /// вызов безвреден: CoreText сообщает код 105 («уже зарегистрирован»),
    /// он считается успехом.
    public static func registerAll() {
        for url in fontFileURLs() {
            var unmanagedError: Unmanaged<CFError>?
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, &unmanagedError)
            // Ошибку 105 (уже зарегистрирован) глушим: результат тот же.
            _ = unmanagedError?.takeRetainedValue()
        }
    }

    /// Файлы встроенных шрифтов в ресурсах пакета.
    public static func fontFileURLs() -> [URL] {
        guard let directory = Bundle.module.url(forResource: "Fonts", withExtension: nil) else {
            return []
        }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []
        return contents
            .filter { $0.pathExtension.lowercased() == "ttf" || $0.pathExtension.lowercased() == "otf" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
