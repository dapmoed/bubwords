import XCTest
import Foundation
import BubwordsCore

/// Тесты процедурных узоров (Задача 9).
final class PatternOrnamentsTests: XCTestCase {

    // MARK: - Все виды дают непустой узор

    func testAllKindsAreNonEmpty() {
        for kind in PatternKind.allCases {
            let shape = patternOrnament(kind, sizeMM: 100, seed: 7)

            XCTAssertFalse(shape.contours.isEmpty, "Вид \(kind.rawValue) должен давать хотя бы один контур")
            XCTAssertGreaterThan(shape.area, 0, "Вид \(kind.rawValue) должен давать положительную площадь")
            for contour in shape.contours {
                XCTAssertGreaterThanOrEqual(contour.count, 3, "Контур вида \(kind.rawValue) должен быть многоугольником")
            }
        }
    }

    // MARK: - Габариты — квадрат со стороной sizeMM и центром в начале координат

    func testBoundsAreSquare() {
        let side = 60.0

        for kind in PatternKind.allCases {
            let shape = patternOrnament(kind, sizeMM: side, seed: 3)

            XCTAssertEqual(shape.bounds.width, side, accuracy: 0.01, "Ширина узора \(kind.rawValue)")
            XCTAssertEqual(shape.bounds.height, side, accuracy: 0.01, "Высота узора \(kind.rawValue)")
            XCTAssertEqual(shape.bounds.center.x, 0, accuracy: 0.01, "Центр узора \(kind.rawValue) по X")
            XCTAssertEqual(shape.bounds.center.y, 0, accuracy: 0.01, "Центр узора \(kind.rawValue) по Y")
        }
    }

    // MARK: - Детерминированность и чувствительность к seed

    func testDeterministic() {
        for kind in PatternKind.allCases {
            let first = patternOrnament(kind, sizeMM: 80, seed: 42)
            let second = patternOrnament(kind, sizeMM: 80, seed: 42)

            XCTAssertEqual(first.contours, second.contours, "Вид \(kind.rawValue) должен быть воспроизводим при одном seed")
        }
    }

    func testDifferentSeedChangesDots() {
        let first = patternOrnament(.dots, sizeMM: 80, seed: 1)
        let second = patternOrnament(.dots, sizeMM: 80, seed: 2)

        XCTAssertNotEqual(first.contours, second.contours, "Разный seed должен менять узор из точек")
    }

    // MARK: - Полосы занимают примерно половину квадрата

    func testStripesCoverHalfArea() {
        let side = 100.0
        let shape = patternOrnament(.stripes, sizeMM: side, seed: 0)
        let fraction = shape.area / (side * side)

        XCTAssertGreaterThan(fraction, 0.45, "Полосы должны покрывать больше 45% квадрата")
        XCTAssertLessThan(fraction, 0.55, "Полосы должны покрывать меньше 55% квадрата")
    }

    // MARK: - Соты: у каждой ячейки есть внутренняя дырка

    func testHoneycombHasHoles() {
        let shape = patternOrnament(.honeycomb, sizeMM: 100, seed: 0)

        // Внешние шестиугольники ориентированы против часовой стрелки (положительная
        // ориентированная площадь), дырки — по часовой.
        let cells = shape.contours.filter { OrnamentShape.signedArea($0) > 0 }.count

        XCTAssertGreaterThan(cells, 0, "Должна быть хотя бы одна ячейка")
        XCTAssertGreaterThan(shape.contours.count, cells, "Контуров должно быть больше, чем ячеек: у каждой ячейки есть дырка")
        XCTAssertGreaterThan(shape.area, 0, "Площадь сот должна быть положительной")
    }
}
