import XCTest
import CoreGraphics
import Foundation
import BubwordsCore

/// Генераторы тестовых картинок для трассировки орнаментов.
///
/// Все фигуры рисуются в пикселях с началом в левом верхнем углу (Y вниз),
/// как в растровых файлах. Геометрия задаётся в миллиметрах и переводится
/// в пиксели шагом `pixelSizeMM`.
enum OrnamentTestImages {

    /// Растровое изображение с прозрачным фоном (alpha) или белым фоном без альфы.
    static func make(
        widthMM: Double,
        heightMM: Double,
        pixelSizeMM: Double,
        opaqueBackground: Bool = false,
        draw: (CGContext, CGSize) -> Void
    ) -> CGImage {
        let width = max(1, Int((widthMM / pixelSizeMM).rounded()))
        let height = max(1, Int((heightMM / pixelSizeMM).rounded()))
        let space = CGColorSpaceCreateDeviceRGB()
        let alphaInfo: CGImageAlphaInfo = opaqueBackground ? .noneSkipLast : .premultipliedLast
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: alphaInfo.rawValue
        ) else {
            fatalError("Не удалось создать растровый контекст")
        }

        // Переворачиваем систему координат: Y вниз, как в растровом файле.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        if opaqueBackground {
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        } else {
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        }

        draw(context, CGSize(width: width, height: height))
        guard let image = context.makeImage() else {
            fatalError("Не удалось получить изображение из контекста")
        }
        return image
    }

    /// Круг, залитый сплошным цветом.
    static func filledCircle(
        radiusMM: Double,
        canvasMM: Double = 12,
        pixelSizeMM: Double = 0.1
    ) -> CGImage {
        make(widthMM: canvasMM, heightMM: canvasMM, pixelSizeMM: pixelSizeMM) { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = CGFloat(radiusMM / pixelSizeMM)
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fillEllipse(in: CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            ))
        }
    }

    /// Кольцо: внешний круг залит, внутренний вырезан.
    static func ring(
        outerRadiusMM: Double,
        innerRadiusMM: Double,
        canvasMM: Double = 12,
        pixelSizeMM: Double = 0.1
    ) -> CGImage {
        make(widthMM: canvasMM, heightMM: canvasMM, pixelSizeMM: pixelSizeMM) { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = CGFloat(outerRadiusMM / pixelSizeMM)
            let inner = CGFloat(innerRadiusMM / pixelSizeMM)
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fillEllipse(in: CGRect(
                x: center.x - outer,
                y: center.y - outer,
                width: outer * 2,
                height: outer * 2
            ))
            // Вырезаем дырку режимом очистки.
            context.setBlendMode(.clear)
            context.fillEllipse(in: CGRect(
                x: center.x - inner,
                y: center.y - inner,
                width: inner * 2,
                height: inner * 2
            ))
            context.setBlendMode(.normal)
        }
    }

    /// Прямоугольная полоса.
    static func strip(
        lengthMM: Double,
        widthMM: Double,
        canvasMM: CGSize,
        pixelSizeMM: Double = 0.1
    ) -> CGImage {
        make(
            widthMM: canvasMM.width,
            heightMM: canvasMM.height,
            pixelSizeMM: pixelSizeMM
        ) { context, size in
            let length = CGFloat(lengthMM / pixelSizeMM)
            let width = CGFloat(widthMM / pixelSizeMM)
            let origin = CGPoint(
                x: (size.width - length) / 2,
                y: (size.height - width) / 2
            )
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: origin.x, y: origin.y, width: length, height: width))
        }
    }

    /// SVG-строка с кругом радиусом `radiusMM` в холсте `canvasMM`.
    static func circleSVG(radiusMM: Double, canvasMM: Double = 12) -> String {
        let center = canvasMM / 2
        return """
        <svg xmlns="http://www.w3.org/2000/svg" width="\(canvasMM)" height="\(canvasMM)" \
        viewBox="0 0 \(canvasMM) \(canvasMM)">\
        <circle cx="\(center)" cy="\(center)" r="\(radiusMM)"/>\
        </svg>
        """
    }
}

final class OrnamentTracerTests: XCTestCase {

    // MARK: - Фикстуры

    /// SVG-файл черепашки из репозитория: грузится по пути относительно файла теста.
    private func turtleData() throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/turtle.svg")
        return try Data(contentsOf: url)
    }

    // MARK: - Тесты

    func testFilledCircleArea() throws {
        let svg = OrnamentTestImages.circleSVG(radiusMM: 5)
        let shape = try traceOrnament(.svg(Data(svg.utf8)))

        XCTAssertEqual(shape.contours.count, 1, "У круга должен быть один контур")
        let expected = Double.pi * 25
        XCTAssertEqual(shape.area, expected, accuracy: expected * 0.02, "Площадь круга расходится с π·25")
        XCTAssertEqual(shape.bounds.width, 10, accuracy: 0.2, "Ширина круга — диаметр 10 мм")
        XCTAssertEqual(shape.bounds.height, 10, accuracy: 0.2, "Высота круга — диаметр 10 мм")
    }

    func testRingKeepsHole() throws {
        let image = OrnamentTestImages.ring(outerRadiusMM: 5, innerRadiusMM: 3)
        let shape = try traceOrnament(.raster(image))

        XCTAssertEqual(shape.contours.count, 2, "У кольца внешний контур и дырка")
        let expected = Double.pi * (25 - 9)
        XCTAssertEqual(shape.area, expected, accuracy: expected * 0.03, "Площадь кольца расходится с π(25 − 9)")
    }

    func testTwemojiTurtleIsTraced() throws {
        let shape = try traceOrnament(.svg(try turtleData()))

        XCTAssertFalse(shape.contours.isEmpty, "Черепашка должна трассироваться в контуры")
        XCTAssertGreaterThan(shape.area, 10, "Площадь черепашки должна быть заметной")
        XCTAssertLessThanOrEqual(shape.bounds.width, 37, "Габарит не должен превышать viewBox 36 мм")
        XCTAssertLessThanOrEqual(shape.bounds.height, 37, "Габарит не должен превышать viewBox 36 мм")
        XCTAssertGreaterThan(shape.bounds.width, 30, "Черепашка занимает всю ширину холста")
        XCTAssertGreaterThan(shape.bounds.height, 15, "Черепашка занимает нижнюю часть холста")
    }

    func testThinStrokeSurvives() throws {
        let image = OrnamentTestImages.strip(
            lengthMM: 20,
            widthMM: 1.5,
            canvasMM: CGSize(width: 24, height: 4)
        )
        let shape = try traceOrnament(.raster(image))

        XCTAssertEqual(shape.contours.count, 1, "У полосы один контур")
        XCTAssertEqual(shape.area, 30, accuracy: 3, "Площадь полосы — 20 × 1,5 = 30 мм²")
    }

    func testSpecksAreDropped() throws {
        let pixelSizeMM = 0.02
        let canvasMM = 12.0
        let image = OrnamentTestImages.make(
            widthMM: canvasMM,
            heightMM: canvasMM,
            pixelSizeMM: pixelSizeMM
        ) { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = CGFloat(5 / pixelSizeMM)
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fillEllipse(in: CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            ))

            // Пылинка площадью 0,05 мм² рядом с основной фигурой.
            let speckRadius = CGFloat(sqrt(0.05 / Double.pi) / pixelSizeMM)
            context.fillEllipse(in: CGRect(
                x: center.x + radius + 30,
                y: center.y - speckRadius,
                width: speckRadius * 2,
                height: speckRadius * 2
            ))
        }

        let shape = try traceOrnament(.raster(image), options: TraceOptions(pixelSizeMM: pixelSizeMM))

        XCTAssertEqual(shape.contours.count, 1, "Пылинка не должна попасть в контуры")
        for contour in shape.contours {
            XCTAssertGreaterThan(abs(OrnamentShape.signedArea(contour)), 0.3)
        }
    }

    func testOpaqueImageUsesLuminance() throws {
        let image = OrnamentTestImages.make(
            widthMM: 12,
            heightMM: 12,
            pixelSizeMM: 0.1,
            opaqueBackground: true
        ) { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = CGFloat(5 / 0.1)
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fillEllipse(in: CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            ))
        }

        XCTAssertEqual(image.alphaInfo, .noneSkipLast, "У тестовой картинки не должно быть альфа-канала")

        let shape = try traceOrnament(.raster(image))
        XCTAssertEqual(shape.contours.count, 1, "Чёрный круг на белом фоне даёт один контур")
        XCTAssertEqual(shape.bounds.width, 10, accuracy: 0.3)
        XCTAssertEqual(shape.bounds.height, 10, accuracy: 0.3)
    }

    func testTransformScalesRotatesAndMirrors() throws {
        let square = OrnamentShape(
            contours: [[
                Vec2(x: -5, y: -5),
                Vec2(x: 5, y: -5),
                Vec2(x: 5, y: 5),
                Vec2(x: -5, y: 5)
            ]],
            bounds: Rect2(min: Vec2(x: -5, y: -5), max: Vec2(x: 5, y: 5))
        )

        let scaled = transformed(square, sizeMM: 20, rotationDegrees: 0, mirrored: false, center: Vec2(x: 0, y: 0))
        XCTAssertEqual(scaled.bounds.width, 20, accuracy: 0.001, "sizeMM задаёт больший габарит")
        XCTAssertEqual(scaled.bounds.height, 20, accuracy: 0.001, "sizeMM задаёт больший габарит")

        let rotated = transformed(square, sizeMM: 20, rotationDegrees: 45, mirrored: false, center: Vec2(x: 0, y: 0))
        let diagonal = 20 * sqrt(2)
        XCTAssertEqual(rotated.bounds.width, diagonal, accuracy: 0.01, "Поворот на 45° даёт 20·√2")
        XCTAssertEqual(rotated.bounds.height, diagonal, accuracy: 0.01, "Поворот на 45° даёт 20·√2")

        // Асимметричная фигура: зеркало меняет знак X относительно её центра.
        let trapezoid = OrnamentShape(
            contours: [[
                Vec2(x: -5, y: -5),
                Vec2(x: 5, y: -5),
                Vec2(x: 2, y: 5),
                Vec2(x: -2, y: 5)
            ]],
            bounds: Rect2(min: Vec2(x: -5, y: -5), max: Vec2(x: 5, y: 5))
        )
        let mirrored = transformed(trapezoid, sizeMM: 10, rotationDegrees: 0, mirrored: true, center: Vec2(x: 0, y: 0))
        XCTAssertEqual(mirrored.bounds.min.x, -trapezoid.bounds.max.x, accuracy: 0.001, "Зеркало меняет знак X")
        XCTAssertEqual(mirrored.bounds.max.x, -trapezoid.bounds.min.x, accuracy: 0.001, "Зеркало меняет знак X")
        XCTAssertEqual(mirrored.bounds.height, trapezoid.bounds.height, accuracy: 0.001, "Зеркало не меняет Y")
    }

    func testUnreadableSourceThrows() {
        XCTAssertThrowsError(try traceOrnament(.svg(Data("не картинка".utf8)))) { error in
            XCTAssertEqual(error as? TraceError, .unreadableImage)
        }
    }

    func testEmptyResultThrows() throws {
        let image = OrnamentTestImages.make(widthMM: 12, heightMM: 12, pixelSizeMM: 0.1) { _, _ in }
        XCTAssertThrowsError(try traceOrnament(.raster(image))) { error in
            XCTAssertEqual(error as? TraceError, .emptyResult)
        }
    }
}
