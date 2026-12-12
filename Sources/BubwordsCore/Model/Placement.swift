import Foundation

/// Правила размещения орнамента на букве.
///
/// Доли считаются от габаритов буквы: размер орнамента задаётся как доля
/// высоты буквы, а ширина ограничена долей ширины буквы.
public enum OrnamentPlacementLimits {
    /// Размер нового орнамента: доля высоты буквы.
    public static let defaultSizeRatio: Double = 0.35
    /// Максимальная ширина орнамента: доля ширины буквы.
    public static let maxWidthRatio: Double = 0.9
    /// Минимальный размер орнамента: доля высоты буквы.
    public static let minSizeRatio: Double = 0.05
    /// Максимальный размер орнамента: доля высоты буквы.
    public static let maxSizeRatio: Double = 2.0
}

/// Положение орнамента по умолчанию: по центру буквы, размер 60% высоты.
///
/// - Parameters:
///   - outline: контур буквы;
///   - ornament: форма орнамента.
///
/// `OrnamentPlacement.center` — смещение относительно центра габаритов
/// буквы, поэтому для «орнамента по центру буквы» смещение нулевое.
/// Размер (`sizeMM`) — больший габарит орнамента: 60% высоты буквы, но не
/// больше 90% ширины буквы (иначе орнамент не поместится в узкую букву).
public func defaultPlacement(for outline: GlyphOutline, ornament: OrnamentShape) -> OrnamentPlacement {
    let bounds = outline.bounds
    let byHeight = bounds.height * OrnamentPlacementLimits.defaultSizeRatio

    let aspect = ornamentWidthRatio(ornament)
    var size = byHeight
    if aspect > 0, bounds.width > 0 {
        let byWidth = bounds.width * OrnamentPlacementLimits.maxWidthRatio / aspect
        size = min(byHeight, byWidth)
    }

    return OrnamentPlacement(center: Vec2(x: 0, y: 0), sizeMM: max(size, 0))
}

/// Доля ширины орнамента от его большего габарита.
private func ornamentWidthRatio(_ ornament: OrnamentShape) -> Double {
    let longest = max(ornament.bounds.width, ornament.bounds.height)
    guard longest > 0 else { return 1 }
    return ornament.bounds.width / longest
}

/// Ограничивает размер орнамента диапазоном 5…200% высоты буквы.
public func clampedOrnamentSize(_ sizeMM: Double, letterHeightMM: Double) -> Double {
    guard letterHeightMM > 0 else { return max(sizeMM, 0) }
    let lower = letterHeightMM * OrnamentPlacementLimits.minSizeRatio
    let upper = letterHeightMM * OrnamentPlacementLimits.maxSizeRatio
    return min(max(sizeMM, lower), upper)
}

/// Смещает орнамент относительно центра буквы.
public func movedPlacement(_ placement: OrnamentPlacement, by delta: Vec2) -> OrnamentPlacement {
    var result = placement
    result.center = Vec2(
        x: placement.center.x + delta.x,
        y: placement.center.y + delta.y
    )
    return result
}

/// Меняет размер орнамента с ограничением по высоте буквы.
public func resizedPlacement(
    _ placement: OrnamentPlacement,
    to sizeMM: Double,
    letterHeightMM: Double
) -> OrnamentPlacement {
    var result = placement
    result.sizeMM = clampedOrnamentSize(sizeMM, letterHeightMM: letterHeightMM)
    return result
}

/// Поворачивает орнамент против часовой стрелки.
public func rotatedPlacement(_ placement: OrnamentPlacement, by degrees: Double) -> OrnamentPlacement {
    var result = placement
    var angle = (placement.rotationDegrees + degrees).truncatingRemainder(dividingBy: 360)
    if angle < 0 { angle += 360 }
    result.rotationDegrees = angle
    return result
}

extension Project {

    /// Назначает орнамент букве вместе с его положением.
    public mutating func setOrnament(
        letterIndex: Int,
        id: String,
        placement: OrnamentPlacement
    ) {
        ornamentIDs[letterIndex] = id
        ornaments[letterIndex] = placement
    }

    /// Убирает орнамент с буквы: и идентификатор, и положение.
    public mutating func removeOrnament(letterIndex: Int) {
        ornamentIDs.removeValue(forKey: letterIndex)
        ornaments.removeValue(forKey: letterIndex)
    }

    /// Смещает орнамент относительно центра буквы.
    public mutating func moveOrnament(letterIndex: Int, by delta: Vec2) {
        guard let current = ornaments[letterIndex] else { return }
        ornaments[letterIndex] = movedPlacement(current, by: delta)
    }

    /// Меняет размер орнамента с ограничением по высоте буквы.
    public mutating func resizeOrnament(
        letterIndex: Int,
        to sizeMM: Double,
        letterHeightMM: Double
    ) {
        guard let current = ornaments[letterIndex] else { return }
        ornaments[letterIndex] = resizedPlacement(
            current,
            to: sizeMM,
            letterHeightMM: letterHeightMM
        )
    }

    /// Поворачивает орнамент против часовой стрелки.
    public mutating func rotateOrnament(letterIndex: Int, by degrees: Double) {
        guard let current = ornaments[letterIndex] else { return }
        ornaments[letterIndex] = rotatedPlacement(current, by: degrees)
    }

    /// Зеркалит орнамент относительно оси Y.
    public mutating func mirrorOrnament(letterIndex: Int) {
        guard var current = ornaments[letterIndex] else { return }
        current.mirrored.toggle()
        ornaments[letterIndex] = current
    }
}
