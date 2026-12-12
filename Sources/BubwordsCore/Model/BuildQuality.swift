import Foundation

/// Уровень качества сборки тела.
///
/// `preview` — быстрый и лёгкий вариант для экрана: крупная сетка
/// уровневого множества, больший допуск уточнения и крупный шаг растра при
/// трассировке орнаментов. `export` — вариант для файла: мелкая сетка и
/// малый допуск, тело гладкое и точное.
///
/// Уровень качества входит в ключ кэша тела буквы: тело, собранное для
/// превью, нельзя использовать для экспорта.
public enum BuildQuality: Sendable, Equatable {
    /// Предпросмотр на экране: сборка быстрее, тело легче.
    case preview
    /// Экспорт в файл: сборка точнее, тело тяжелее.
    case export

    /// Параметры трассировки орнаментов для этого уровня качества.
    public var traceOptions: TraceOptions {
        switch self {
        case .preview:
            return TraceOptions(
                pixelSizeMM: 0.2,
                maxPixels: 1024,
                threshold: 0.5,
                simplifyMM: 0.08,
                minAreaMM2: 0.3
            )
        case .export:
            return TraceOptions(
                pixelSizeMM: 0.1,
                maxPixels: 2048,
                threshold: 0.5,
                simplifyMM: 0.04,
                minAreaMM2: 0.3
            )
        }
    }

    /// Допуск уточнения геометрии, мм.
    ///
    /// Меньше допуск — больше треугольников и точнее поверхность.
    public var refineToleranceMM: Double {
        switch self {
        case .preview: return 0.15
        case .export: return 0.03
        }
    }

    /// Шаг сетки уровневого множества, мм.
    ///
    /// Тело буквы строится как изоповерхность знаковой функции расстояния на
    /// сетке с этим шагом. Для превью сетка грубее — тело получается легче и
    /// строится заметно быстрее.
    public var levelSetEdgeLengthMM: Double {
        switch self {
        case .preview: return 0.7
        case .export: return 0.5
        }
    }

    /// Название уровня качества для интерфейса.
    public var displayName: String {
        switch self {
        case .preview: return "Предпросмотр"
        case .export: return "Экспорт"
        }
    }
}
