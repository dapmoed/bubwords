import XCTest
import Foundation
import BubwordsCore
@testable import BubwordsGeometry

/// Расширение штриха: буква становится массивнее, контур — шире.
final class StrokeExpansionTests: XCTestCase {

    func testExpansionGrowsBody() throws {
        let outline = try LetterTestSupport.outline(of: "B")

        let plain = solidStats(try makeLetterBody(
            outline,
            shape: LetterShape(thicknessMM: 22, roundnessMM: 8)
        ))
        let fat = solidStats(try makeLetterBody(
            outline,
            shape: LetterShape(thicknessMM: 22, roundnessMM: 8, strokeExpansionMM: 3)
        ))

        XCTAssertTrue(fat.isClosed, "Раздутая буква должна оставаться замкнутой")
        XCTAssertGreaterThan(
            fat.volumeMM3,
            plain.volumeMM3,
            "Раздутый штрих должен давать больший объём"
        )
        XCTAssertGreaterThan(
            fat.bounds.max.x - fat.bounds.min.x,
            plain.bounds.max.x - plain.bounds.min.x,
            "Раздутая буква должна быть шире"
        )
    }

    func testExpansionKeepsBottomOnPlate() throws {
        let outline = try LetterTestSupport.outline(of: "B")
        let stats = solidStats(try makeLetterBody(
            outline,
            shape: LetterShape(thicknessMM: 22, roundnessMM: 8, strokeExpansionMM: 3)
        ))
        XCTAssertEqual(stats.bounds.min.z, 0, accuracy: 0.05, "Низ буквы лежит на столе")
    }

    func testNegativeExpansionIsRejected() throws {
        let outline = try LetterTestSupport.outline(of: "B")
        XCTAssertThrowsError(
            try makeLetterBody(
                outline,
                shape: LetterShape(thicknessMM: 22, roundnessMM: 8, strokeExpansionMM: -1)
            )
        )
    }
}

/// Раздувание контура в 2D — то же, что делает тело.
final class ExpandedOutlineTests: XCTestCase {

    func testExpandedOutlineIsWider() throws {
        let outline = try LetterTestSupport.outline(of: "B")
        let expanded = try expandedOutline(outline, by: 3)

        XCTAssertLessThan(
            expanded.bounds.min.x,
            outline.bounds.min.x,
            "Контур должен расшириться влево"
        )
        XCTAssertGreaterThan(
            expanded.bounds.max.x,
            outline.bounds.max.x,
            "Контур должен расшириться вправо"
        )
        XCTAssertGreaterThan(expanded.bounds.width, outline.bounds.width)
    }

    func testZeroExpansionKeepsOutline() throws {
        let outline = try LetterTestSupport.outline(of: "B")
        let expanded = try expandedOutline(outline, by: 0)
        XCTAssertEqual(expanded.bounds, outline.bounds)
    }
}

/// Самая толстая точка буквы — на неё кладётся орнамент.
final class DeepestPointTests: XCTestCase {

    func testDeepestPointLiesInsideLetter() throws {
        let outline = try LetterTestSupport.outline(of: "B")
        let point = try XCTUnwrap(deepestPoint(in: outline), "Точка должна найтись")

        let section = try letterSection(outline)
        let polygons = section.polygons()
        var inside = false
        for polygon in polygons {
            var crossings = 0
            let vertices = polygon.vertices
            for index in vertices.indices {
                let a = vertices[index]
                let b = vertices[(index + 1) % vertices.count]
                if (a.y > point.y) != (b.y > point.y) {
                    let t = (point.y - a.y) / (b.y - a.y)
                    let x = a.x + t * (b.x - a.x)
                    if x > point.x { crossings += 1 }
                }
            }
            if crossings % 2 == 1 { inside = true }
        }
        XCTAssertTrue(inside, "Точка должна лежать внутри буквы")
    }
}

/// Покрытие буквы орнаментом.
final class OrnamentCoverageTests: XCTestCase {

    /// Квадратный орнамент.
    private func square(size: Double) -> OrnamentShape {
        let half = size / 2
        let contour = [
            Vec2(x: -half, y: -half),
            Vec2(x: half, y: -half),
            Vec2(x: half, y: half),
            Vec2(x: -half, y: half)
        ]
        return OrnamentShape(
            contours: [contour],
            bounds: Rect2(min: Vec2(x: -half, y: -half), max: Vec2(x: half, y: half))
        )
    }

    func testCoverageIsFraction() throws {
        let outline = try LetterTestSupport.outline(of: "B")
        let placement = OrnamentPlacement(center: Vec2(x: 0, y: 0), sizeMM: 20)
        let ratio = OrnamentCoverage.ratio(
            outline: outline,
            ornament: square(size: 20),
            placement: placement
        )
        XCTAssertGreaterThan(ratio, 0, "Орнамент в центре буквы что-то закрывает")
        XCTAssertLessThanOrEqual(ratio, 1, "Покрытие не может быть больше буквы")
    }

    func testCoverageIsZeroWhenOrnamentIsAway() throws {
        let outline = try LetterTestSupport.outline(of: "B")
        let placement = OrnamentPlacement(center: Vec2(x: 500, y: 500), sizeMM: 20)
        let ratio = OrnamentCoverage.ratio(
            outline: outline,
            ornament: square(size: 20),
            placement: placement
        )
        XCTAssertEqual(ratio, 0, accuracy: 1e-9, "Орнамент вне буквы ничего не закрывает")
    }
}
