import XCTest
import Foundation
import BubwordsCore
@testable import BubwordsGeometry
import Manifold3D

/// Общие фикстуры тестов рельефа.
enum ReliefFixtures {
    /// Толщина тела буквы, мм.
    static let thickness = LetterShape().thicknessMM

    /// Контур буквы «B».
    static let outline = LetterFixtures.roundedBOutline
    /// «B» — тело «надутого» штриха.
    static let body = LetterFixtures.roundedBBody
    /// «B» — точная призма с плоским верхом.
    static let prismBody = LetterFixtures.roundedBPrism

    /// Круглый орнамент заданного радиуса.
    static func disc(radius: Double) -> OrnamentShape {
        OrnamentShape(
            contours: [
                LetterTestSupport.circleContour(center: Vec2(x: 0, y: 0), radius: radius)
            ],
            bounds: Rect2(
                min: Vec2(x: -radius, y: -radius),
                max: Vec2(x: radius, y: radius)
            )
        )
    }

    /// Точка максимальной высоты тела — вершина купола.
    static let peak: Vec2 = {
        var best = body.vertices[0]
        for vertex in body.vertices where vertex.z > best.z {
            best = vertex
        }
        return Vec2(x: best.x, y: best.y)
    }()

    /// Размещение орнамента относительно центра габаритов буквы.
    static func placement(at point: Vec2, sizeMM: Double) -> OrnamentPlacement {
        let center = outline.bounds.center
        return OrnamentPlacement(
            center: Vec2(x: point.x - center.x, y: point.y - center.y),
            sizeMM: sizeMM
        )
    }

    /// Знаковое расстояние до контура буквы (положительное внутри).
    static let contourDistance = ContourDistance(contours: outline.contours)

    /// Профиль буквы — тот же, что и при построении тела.
    static let profile = LetterProfile(
        outline: outline,
        shape: LetterShape(thicknessMM: thickness)
    )

    /// Высота верхней поверхности буквы в точке плана.
    static func topHeight(at point: Vec2) -> Double {
        profile.topHeight(at: point)
    }
}

final class ReliefTests: XCTestCase {

    // MARK: - Выпуклый рельеф

    func testEmbossRaisesAndAddsVolume() throws {
        let body = ReliefFixtures.body
        let relief = ReliefSpec(mode: .emboss, depthMM: 2.5, softnessMM: 1.0, edgeMarginMM: 3.0)
        let placement = ReliefFixtures.placement(at: ReliefFixtures.peak, sizeMM: 18)

        let footprint = try ornamentFootprint(
            outline: ReliefFixtures.outline,
            ornament: ReliefFixtures.disc(radius: 9),
            placement: placement,
            relief: relief
        )
        XCTAssertFalse(footprint.isEmpty, "След орнамента должен быть непустым")

        let result = try applyRelief(
            body: body,
            footprint: footprint,
            thicknessMM: ReliefFixtures.thickness,
            relief: relief
        )

        let bodyStats = solidStats(body)
        let resultStats = solidStats(result)
        XCTAssertGreaterThan(
            abs(resultStats.volumeMM3),
            abs(bodyStats.volumeMM3),
            "Выпуклый рельеф должен добавлять объём"
        )
        XCTAssertEqual(
            resultStats.bounds.max.z,
            ReliefFixtures.thickness + relief.depthMM,
            accuracy: 0.1,
            "Верх рельефа должен подняться на глубину рельефа над толщиной буквы"
        )
    }

    // MARK: - Вдавленный рельеф

    func testDebossLowersAndRemovesVolume() throws {
        // Рельеф выдавливается в тело: используем букву с плоской верхом,
        // чтобы верхняя граница тела не «плавала» вместе с куполом.
        let body = ReliefFixtures.prismBody
        let relief = ReliefSpec(mode: .deboss, depthMM: 2.5, softnessMM: 1.0, edgeMarginMM: 3.0)
        let placement = ReliefFixtures.placement(at: ReliefFixtures.peak, sizeMM: 18)

        let footprint = try ornamentFootprint(
            outline: ReliefFixtures.outline,
            ornament: ReliefFixtures.disc(radius: 9),
            placement: placement,
            relief: relief
        )
        XCTAssertFalse(footprint.isEmpty, "След орнамента должен быть непустым")

        let result = try applyRelief(
            body: body,
            footprint: footprint,
            thicknessMM: ReliefFixtures.thickness,
            relief: relief
        )

        let bodyStats = solidStats(body)
        let resultStats = solidStats(result)
        XCTAssertLessThan(
            abs(resultStats.volumeMM3),
            abs(bodyStats.volumeMM3),
            "Вдавленный рельеф должен убирать объём"
        )
        XCTAssertEqual(
            resultStats.bounds.max.z,
            ReliefFixtures.thickness,
            accuracy: 0.01,
            "Вдавленный рельеф не должен поднимать верх буквы"
        )
        XCTAssertEqual(
            resultStats.bounds.min.z,
            0,
            accuracy: 0.001,
            "Низ буквы должен остаться на столе"
        )
    }

    // MARK: - Отступ от края буквы

    func testReliefStaysInsideMargin() throws {
        // Призматическое тело: верх плоский, поэтому материал рельефа —
        // всё, что выше верха буквы.
        let body = ReliefFixtures.prismBody
        let relief = ReliefSpec(mode: .emboss, depthMM: 2.5, softnessMM: 1.0, edgeMarginMM: 3.0)
        // Орнамент шире вершины буквы — след упирается в отступ от края буквы.
        let placement = ReliefFixtures.placement(at: ReliefFixtures.peak, sizeMM: 40)

        let footprint = try ornamentFootprint(
            outline: ReliefFixtures.outline,
            ornament: ReliefFixtures.disc(radius: 20),
            placement: placement,
            relief: relief
        )
        let result = try applyRelief(
            body: body,
            footprint: footprint,
            thicknessMM: ReliefFixtures.thickness,
            relief: relief
        )

        let distance = ReliefFixtures.contourDistance
        var reliefVertices = 0

        for vertex in result.vertices {
            let d = distance.distance(vertex.x, vertex.y)
            guard d > 0 else { continue }
            // Материал рельефа — всё, что выше верхней поверхности буквы.
            guard vertex.z > ReliefFixtures.thickness + 0.5 else { continue }
            reliefVertices += 1
            XCTAssertGreaterThanOrEqual(
                d,
                relief.edgeMarginMM - 0.5,
                "Рельеф не должен выходить за отступ \(relief.edgeMarginMM) мм от края буквы"
            )
        }

        XCTAssertGreaterThan(reliefVertices, 100, "Материал рельефа должен быть измерен")

        // Срез результата на высоте thickness + depth/2 целиком внутри отступа.
        let sliceZ = ReliefFixtures.thickness + relief.depthMM / 2
        var sliceVertices = 0
        for vertex in result.vertices where abs(vertex.z - sliceZ) < 0.5 {
            sliceVertices += 1
            XCTAssertGreaterThanOrEqual(
                distance.distance(vertex.x, vertex.y),
                relief.edgeMarginMM - 0.5,
                "Срез рельефа должен лежать внутри отступа от края буквы"
            )
        }
        XCTAssertGreaterThan(sliceVertices, 0, "Срез на высоте рельефа должен существовать")
    }

    // MARK: - Рельеф повторяет форму буквы

    func testReliefFollowsBodySurface() throws {
        let body = ReliefFixtures.body
        let relief = ReliefSpec(mode: .emboss, depthMM: 2.5, softnessMM: 1.0, edgeMarginMM: 1.0)
        // Орнамент перекрывает всю верхнюю часть буквы: рельеф идёт от
        // вершины буквы к краю.
        let placement = ReliefFixtures.placement(at: ReliefFixtures.peak, sizeMM: 60)

        let footprint = try ornamentFootprint(
            outline: ReliefFixtures.outline,
            ornament: ReliefFixtures.disc(radius: 30),
            placement: placement,
            relief: relief
        )
        let result = try applyRelief(
            body: body,
            footprint: footprint,
            thicknessMM: ReliefFixtures.thickness,
            relief: relief
        )

        // Рельеф — сдвинутая копия тела, поэтому он повторяет его форму: самый
        // высокий его край совпадает с верхом буквы плюс глубина рельефа.
        let bodyTop = solidStats(body).bounds.max.z
        let resultTop = solidStats(result).bounds.max.z
        XCTAssertEqual(
            resultTop,
            bodyTop + relief.depthMM,
            accuracy: 0.4,
            "Рельеф должен подняться над буквой на глубину рельефа"
        )

        // Над поверхностью буквы рельеф не поднимается выше глубины.
        var maxAbove = 0.0
        for vertex in result.vertices {
            let surface = ReliefFixtures.profile.topHeight(
                at: Vec2(x: vertex.x, y: vertex.y)
            )
            // За пределами тела аналитической поверхности нет (там профиль
            // обрывается): такие вершины пропускаем.
            guard surface > 0.5 else { continue }
            maxAbove = max(maxAbove, vertex.z - surface)
        }
        XCTAssertLessThanOrEqual(
            maxAbove,
            relief.depthMM + 0.8,
            "Рельеф не должен подниматься выше глубины над поверхностью буквы"
        )
    }

    // MARK: - Нулевая глубина

    func testZeroDepthIsNoOp() throws {
        let body = ReliefFixtures.body
        let relief = ReliefSpec(mode: .emboss, depthMM: 0, softnessMM: 1.0, edgeMarginMM: 3.0)
        let placement = ReliefFixtures.placement(at: ReliefFixtures.peak, sizeMM: 18)

        let footprint = try ornamentFootprint(
            outline: ReliefFixtures.outline,
            ornament: ReliefFixtures.disc(radius: 9),
            placement: placement,
            relief: relief
        )
        let result = try applyRelief(
            body: body,
            footprint: footprint,
            thicknessMM: ReliefFixtures.thickness,
            relief: relief
        )

        let bodyVolume = abs(solidStats(body).volumeMM3)
        let resultVolume = abs(solidStats(result).volumeMM3)
        XCTAssertEqual(
            resultVolume,
            bodyVolume,
            accuracy: bodyVolume * 0.0001,
            "Нулевая глубина рельефа не должна менять объём"
        )
    }

    // MARK: - След обрезан по букве

    func testFootprintIsClippedToLetter() throws {
        let relief = ReliefSpec(mode: .emboss, depthMM: 2.5, softnessMM: 1.0, edgeMarginMM: 3.0)
        // Орнамент заметно больше буквы.
        let placement = ReliefFixtures.placement(at: ReliefFixtures.peak, sizeMM: 400)

        let letter = try letterSection(ReliefFixtures.outline)
        let inner = letter.offset(amount: -relief.edgeMarginMM)

        let footprint = try ornamentFootprint(
            outline: ReliefFixtures.outline,
            ornament: ReliefFixtures.disc(radius: 200),
            placement: placement,
            relief: relief
        )

        XCTAssertFalse(footprint.isEmpty, "След орнамента не должен быть пустым")
        XCTAssertLessThanOrEqual(
            abs(footprint.area),
            abs(inner.area) * 1.001,
            "След должен быть обрезан по внутренней области буквы"
        )
        XCTAssertEqual(
            abs(footprint.area),
            abs(inner.area),
            accuracy: abs(inner.area) * 0.01,
            "След, целиком покрывающий букву, должен совпадать с внутренней областью"
        )
    }

    // MARK: - Смягчение краёв

    func testSoftnessRoundsReliefEdges() throws {
        // Призматическое тело: верх плоский, поэтому замеры стенки однозначны.
        let body = ReliefFixtures.prismBody
        let placement = ReliefFixtures.placement(at: ReliefFixtures.peak, sizeMM: 18)
        let center = ReliefFixtures.peak

        /// Замеры боковой стенки рельефа: наклон (сужение следа от основания
        /// к вершине) и высота вертикальных уступов.
        func wall(softness: Double) throws -> (taper: Double, step: Double) {
            let relief = ReliefSpec(
                mode: .emboss,
                depthMM: 2.5,
                softnessMM: softness,
                edgeMarginMM: 3.0
            )
            let footprint = try ornamentFootprint(
                outline: ReliefFixtures.outline,
                ornament: ReliefFixtures.disc(radius: 9),
                placement: placement,
                relief: relief
            )
            let result = try applyRelief(
                body: body,
                footprint: footprint,
                thicknessMM: ReliefFixtures.thickness,
                relief: relief
            )

            // Наклон боковой стенки: радиус следа у вершины рельефа и на
            // середине его высоты. При смягчении радиус растёт к вершине.
            var topRadius = 0.0
            var midRadius = 0.0
            for vertex in result.vertices {
                let radius = hypot(vertex.x - center.x, vertex.y - center.y)
                if vertex.z >= ReliefFixtures.thickness + relief.depthMM - 0.15 {
                    topRadius = max(topRadius, radius)
                }
                if vertex.z >= ReliefFixtures.thickness + 0.9,
                   vertex.z <= ReliefFixtures.thickness + 1.1 {
                    midRadius = max(midRadius, radius)
                }
            }

            // Вертикальные уступы ступенчатой стенки: нормаль почти
            // горизонтальна, грань лежит выше верха буквы.
            var worst = 0.0
            for triangle in 0..<(result.indices.count / 3) {
                let base = triangle * 3
                let a = result.vertices[Int(result.indices[base])]
                let b = result.vertices[Int(result.indices[base + 1])]
                let c = result.vertices[Int(result.indices[base + 2])]

                let ux = b.x - a.x
                let uy = b.y - a.y
                let uz = b.z - a.z
                let vx = c.x - a.x
                let vy = c.y - a.y
                let vz = c.z - a.z
                let nx = uy * vz - uz * vy
                let ny = uz * vx - ux * vz
                var nz = ux * vy - uy * vx
                let length = (nx * nx + ny * ny + nz * nz).squareRoot()
                guard length > 0 else { continue }
                nz /= length
                guard abs(nz) <= 0.02 else { continue }

                let minZ = min(a.z, b.z, c.z)
                let maxZ = max(a.z, b.z, c.z)
                guard minZ >= ReliefFixtures.thickness - 0.5 else { continue }
                worst = max(worst, maxZ - minZ)
            }
            return (topRadius - midRadius, worst)
        }

        let sharp = try wall(softness: 0)
        let soft = try wall(softness: 1)

        print(String(
            format: "ЗАМЕР СМЯГЧЕНИЯ: наклон стенки без смягчения %.3f мм, со смягчением %.3f мм; вертикальный уступ %.3f мм",
            sharp.taper, soft.taper, soft.step
        ))

        XCTAssertLessThan(
            sharp.taper,
            0.15,
            "Без смягчения боковая стенка рельефа должна быть вертикальной"
        )
        XCTAssertGreaterThan(
            soft.taper,
            0.35,
            "Смягчение должно наклонить боковую стенку рельефа"
        )
        // Уступы ступенчатой стенки не должны превращаться в высокую
        // вертикальную стенку: их высота — depthMM / число ступеней.
        XCTAssertLessThan(
            soft.step,
            0.6,
            "Вертикальные уступы стенки должны быть ниже 0,6 мм"
        )
    }

    // MARK: - Пустой след орнамента

    func testEmptyFootprintIsReportedClearly() throws {
        let relief = ReliefSpec(mode: .emboss, depthMM: 2.5, softnessMM: 1.0, edgeMarginMM: 3.0)
        // Орнамент целиком вне буквы — след должен оказаться пустым.
        let placement = ReliefFixtures.placement(at: Vec2(x: 500, y: 500), sizeMM: 18)

        XCTAssertThrowsError(
            try ornamentFootprint(
                outline: ReliefFixtures.outline,
                ornament: ReliefFixtures.disc(radius: 9),
                placement: placement,
                relief: relief
            ),
            "Орнамент без пересечения с буквой должен давать ошибку"
        ) { error in
            XCTAssertEqual(
                error as? GeometryError,
                .emptyOutline,
                "Пустой след орнамента должен сообщаться как пустой контур, а не «не Manifold»"
            )
        }
    }

    func testReliefOnEmptyFootprintIsReportedClearly() throws {
        let body = ReliefFixtures.body
        let relief = ReliefSpec(mode: .emboss, depthMM: 2.5, softnessMM: 1.0, edgeMarginMM: 3.0)
        let footprint = CrossSection<Vec2>(polygons: [], fillRule: .nonZero)

        XCTAssertThrowsError(
            try applyRelief(
                body: body,
                footprint: footprint,
                thicknessMM: ReliefFixtures.thickness,
                relief: relief
            ),
            "Рельеф по пустому следу должен давать ошибку"
        ) { error in
            XCTAssertEqual(
                error as? GeometryError,
                .emptyOutline,
                "Пустой след орнамента должен сообщаться как пустой контур, а не «не Manifold»"
            )
        }
    }

    // MARK: - Замкнутость

    func testResultStaysClosed() throws {
        let body = ReliefFixtures.body
        let relief = ReliefSpec(mode: .emboss, depthMM: 2.5, softnessMM: 1.0, edgeMarginMM: 3.0)
        let placement = ReliefFixtures.placement(at: ReliefFixtures.peak, sizeMM: 18)

        let footprint = try ornamentFootprint(
            outline: ReliefFixtures.outline,
            ornament: ReliefFixtures.disc(radius: 9),
            placement: placement,
            relief: relief
        )
        let result = try applyRelief(
            body: body,
            footprint: footprint,
            thicknessMM: ReliefFixtures.thickness,
            relief: relief
        )

        XCTAssertTrue(solidStats(result).isClosed, "Тело с рельефом должно остаться замкнутым")
        XCTAssertGreaterThanOrEqual(
            solidStats(result).bounds.min.z,
            -0.001,
            "Тело с рельефом не должно уходить ниже стола"
        )
    }

    /// Соседние ступени рельефа не должны делить одну грань.
    ///
    /// Если границы ступеней совпадают точно, булева операция объединяет две
    /// грани, лежащие одна на другой: в меше остаётся «двойная стенка» с
    /// нулевой толщиной, и после сварки вершин ребро оказывается общим для
    /// четырёх граней. Такое тело Bambu Studio помечает `manifold = no`.
    func testReliefStepsDoNotShareCoincidentFaces() throws {
        for mode in [ReliefSpec.Mode.emboss, ReliefSpec.Mode.deboss] {
            let body = ReliefFixtures.body
            let relief = ReliefSpec(mode: mode, depthMM: 2.5, softnessMM: 1.0, edgeMarginMM: 3.0)
            let placement = ReliefFixtures.placement(at: ReliefFixtures.peak, sizeMM: 18)

            let footprint = try ornamentFootprint(
                outline: ReliefFixtures.outline,
                ornament: ReliefFixtures.disc(radius: 9),
                placement: placement,
                relief: relief
            )
            let result = try applyRelief(
                body: body,
                footprint: footprint,
                thicknessMM: ReliefFixtures.thickness,
                relief: relief
            )

            let stats = solidStats(result)
            XCTAssertTrue(
                stats.isClosed,
                "Тело с рельефом (режим \(mode)) должно быть замкнутым: у ступеней не должно быть совпадающих граней"
            )
            XCTAssertEqual(
                stats.bounds.min.z,
                0,
                accuracy: 0.001,
                "Низ тела с рельефом (режим \(mode)) должен остаться на столе"
            )
        }
    }
}
