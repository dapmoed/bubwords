# План разработки Bubwords — macOS-приложения для 3D-букв с рельефом

> **Для агентов-исполнителей:** обязательно используй `superpowers:subagent-driven-development` (рекомендуется) или `superpowers:executing-plans`. Шаги отмечены чекбоксами (`- [ ]`) для отслеживания.

**Цель:** нативное macOS-приложение, которое из слова и шрифта делает «надутые» буквы с рельефным орнаментом на каждой букве и отдаёт готовые к печати STL/3MF для Bambu Lab P1S.

**Архитектура:** геометрия строится векторно: контур глифа из CoreText → 2D-сечение (Clipper2) → выдавливание и скругление → булевы операции с рельефом (ядро Manifold через SPM-пакет `manifold-swift`). Ядро разделено на два слоя: `BubwordsCore` (чистый Swift: контуры, трассировка орнаментов, проект, экспорт) и `BubwordsGeometry` (тонкий адаптер к Manifold, требует C++ interop). Приложение на SwiftUI с 3D-превью на SceneKit и 2D-видом сверху для расстановки орнаментов.

**Технологии:** Swift 6.4 (Xcode 27.2), SwiftUI, SceneKit, CoreText, AppKit (растеризация SVG/PNG), SwiftPM; зависимость одна — `manifold-swift` 1.2.1 (внутри Manifold, Clipper2, oneTBB).

**Спека:** отдельного файла нет; требования и принятые решения зафиксированы в разделе «Требования и решения» ниже.

---

## Требования и решения

Принято пользователем:

- Личный инструмент, запуск с этого мака, без подписи, нотаризации и App Store.
- За один раз создаётся слово целиком, у каждой буквы свой орнамент.
- Первая версия: редактор и экспорт STL/3MF; нарезка и отправка на принтер — вручную через Bambu Studio.
- Орнаменты: встроенная библиотека из открытых наборов плюс свои файлы.
- Геометрия: векторный контур и булевы операции.
- Принтер: Bambu Lab P1S, стол 256×256×256 мм, одноцветная печать, рельеф и есть «цвет».

Решения, принятые мной (поправить, если не так):

- Единицы — миллиметры; Z вверх; стол — плоскость z = 0, центр стола в начале координат.
- Низ буквы плоский, скругление только сверху: печать без поддержек.
- Язык интерфейса — русский.
- Сторонние зависимости, кроме `manifold-swift`, не добавляются; сеть во время работы приложения не используется.
- Значения по умолчанию: высота прописной 70 мм, толщина 22 мм, радиус скругления 8 мм, глубина рельефа 2,5 мм, смягчение рельефа 1 мм, отступ орнамента от края буквы 3 мм.

## Что уже проверено на этой машине

Проверено:

- `manifold-swift` 1.2.1 подтягивается через SPM, C++-часть (Manifold, Clipper2, oneTBB) собирается без ошибок. Модуль импортируется как `Manifold3D` (в README пакета написано `Manifold` — это устарело).
- В пакете есть: `CrossSection` (создание из полигонов, `offset`, булевы операции, `extrude`), `Manifold` (`boolean`, `translate`, `refine(edgeLength:)`, `refine(tolerance:)`, `smoothOut`, `levelSet`, `minkowskiSum`, `slice`, `meshGL`, `status`, `volume`). Свои типы векторов нужно объявить самому (протоколы `Vector2`/`Vector3`).
- Быстрого «сферического» скругления (`Offset`) в C++ API нет — скругление придётся делать другими средствами.
- `NSImage(data:)` нативно читает SVG — растеризация орнаментов возможна без WebKit.
- Bambu Studio 2.09.01.70 установлен; CLI `/Applications/BambuStudio.app/Contents/MacOS/BambuStudio` умеет `--info`, `--slice`, `--export-3mf`, `--export-png`, `--arrange`, `--outputdir`. При любом запуске CLI пишет `result.json` в текущий каталог, поэтому запускать его нужно из каталога вывода, а не из корня репозитория.
- В системе есть скруглённый шрифт Arial Rounded Bold (`ArialRoundedMTBold`).
- SVG из набора Twemoji (`1f422`, черепаха) скачивается; в нём пути с командами `M C S c m s z` и элемент `<circle>`. Пути к Noto Emoji, которые я пробовал, отдают 404.

Не проверено:

- Пробная программа в `spike/` написана, но не собирается (известная ошибка: `footprint.area()` — `area` является свойством, а не методом). STL не получен, в Bambu Studio ничего не открывалось.
- Качество скругления — главный риск выбранного подхода — неизвестно. Этому посвящена Задача 1.

## Риски

- **Скругление.** Радиус и равномерность «подушки» зависят от метода; при провале запасной вариант — карта высот (сетка по расстоянию до края) вместо векторного ядра. Решение принимается в Задаче 1.
- **Шрифты.** Пересекающиеся и самопересекающиеся контуры, вариативные шрифты. Смягчение: заполнение `nonZero` и булево объединение.
- **Качество булевых операций на совпадающих гранях.** Колонки орнамента делаются заведомо выше тела, чтобы не было совпадающих плоскостей.
- **Размер сетки и время сборки** для длинных слов. Смягчение: кэш по буквам, два уровня качества, отмена сборки (Задача 13).
- **Тонкие детали орнамента** (< 1,2 мм) не напечатаются соплом 0,4 мм. Смягчение: предупреждения (Задача 8).

---

## Global Constraints

- Платформа: macOS 14 и новее; сборка Xcode 27.2, Swift 6, режим языка Swift 6.
- Зависимости: только `https://github.com/tomasf/manifold-swift.git`, версия закреплена точно (`exact: "1.2.1"`).
- Целевые модули, которые импортируют `Manifold3D`, обязаны иметь `swiftSettings: [.interoperabilityMode(.Cxx)]`; приложение `Manifold3D` напрямую не импортирует.
- Единицы — миллиметры; Z вверх; z = 0 — стол; центр стола в начале координат; габариты стола 256×256×256 мм.
- Любое тело, отдаваемое на экспорт, обязано быть замкнутым (статус Manifold «ок»); экспорт не-Manifold запрещён.
- Интерфейс и сообщения — на русском языке.
- Сеть во время работы приложения не используется; библиотека орнаментов лежит в ресурсах пакета.
- Каталог `spike/` — черновой, в git не попадает.

## Review Focus

1. Шрифты с наложенными и самопересекающимися контурами (в том числе вариативные) — тело должно оставаться одним корректным телом. Проверяется в Задачах 2 и 4.
2. Кириллица, буквы с дырами и несколькими контурами, пробелы и знаки — в Задачах 2 и 6.
3. Орнамент, выходящий за край буквы, и линии тоньше 1,2 мм — в Задачах 5 и 8.
4. Слово шире стола 256 мм и буквы выше 256 мм — в Задачах 6 и 8.
5. Долгая сборка длинного слова — интерфейс не должен подвисать (Задача 13).
6. Вырожденные параметры: пустой текст, нулевое скругление, нулевая глубина рельефа, пустой орнамент — в Задачах 4, 5, 6.

---

## Структура файлов

```
Package.swift                                  манифест: BubwordsCore, BubwordsGeometry, bubwords-cli, BubwordsApp, тесты
Sources/
  BubwordsCore/                                чистый Swift, без C++ interop
    Geometry/Vec.swift                         Vec2, Vec3, Rect2
    Geometry/TriangleMesh.swift                TriangleMesh, SolidStats, проверка замкнутости
    Fonts/FontRef.swift                        FontRef, FontError, регистрация пользовательских шрифтов
    Fonts/GlyphOutline.swift                   контур глифа, разбиение кривых, раскладка слова
    Ornaments/OrnamentShape.swift              OrnamentShape, преобразования (масштаб, поворот, зеркало)
    Ornaments/OrnamentTracer.swift             растеризация SVG/PNG → контуры
    Ornaments/PatternOrnaments.swift           процедурные узоры
    Ornaments/OrnamentLibrary.swift            встроенная библиотека, индекс, импорт своих файлов
    Model/Project.swift                        проект (Codable): слово, шрифт, форма, орнаменты
    Model/WordLayout.swift                     раскладка букв, габариты на столе
    Checks/Printability.swift                  предупреждения перед печатью
    Export/STLWriter.swift                     STL (запись и чтение)
    Export/ThreeMFWriter.swift                 3MF (запись и чтение)
    Export/MeshNormals.swift                   нормали с порогом излома для превью
    Resources/Ornaments/                       SVG-файлы, index.json, текст лицензии
  BubwordsGeometry/                            адаптер к Manifold (C++ interop)
    ManifoldVectors.swift                      адаптеры Vec2/Vec3 ↔ типы Manifold
    LetterBody.swift                           тело буквы со скруглением
    Relief.swift                               рельеф (выпуклый и вдавленный)
    WordBuilder.swift                          сборка слова, размещение на столе
    BuildCache.swift                           кэш по буквам, уровни качества
  bubwords-cli/main.swift                      генерация слова из командной строки
  BubwordsApp/                                 SwiftUI-приложение
    BubwordsApp.swift                          точка входа
    Editor/EditorModel.swift                   состояние редактора, сборка, отмена
    Editor/EditorView.swift                    основной экран
    Editor/WordPanel.swift                     слово, шрифт, форма
    Editor/LettersPanel.swift                  список букв и их орнаментов
    Editor/InspectorPanel.swift                параметры рельефа
    Editor/TopPlacementView.swift              2D-вид сверху, перетаскивание орнамента
    Editor/OrnamentBrowser.swift               библиотека и импорт
    Editor/Preview3DView.swift                 SceneKit-превью
    Editor/ProjectDocument.swift               сохранение и открытие проекта
Tests/
  BubwordsCoreTests/                           тесты чистого слоя
  BubwordsGeometryTests/                       тесты геометрии (C++ interop)
Scripts/
  fetch-ornaments.sh                           загрузка набора орнаментов
  make-app.sh                                  сборка Bubwords.app
docs/spike-rounding.md                         вердикт по методу скругления (Задача 1)
```

---

### Задача 1: выбрать метод скругления (проба)

Продолжает черновой пакет `spike/`. Это исследование, а не продуктовый код: тестов нет, результат — вердикт.

**Файлы:**
- Изменить: `spike/Sources/spike/main.swift`
- Создать: `docs/spike-rounding.md`, `.gitignore`
- Вспомогательные: `spike/out/*` (STL и изображения, в git не идут)

**Интерфейсы:**
- Потребляет: ничего.
- Выдаёт: выбранный метод скругления и его параметры, на которые ссылаются Задачи 4 и 5.

- [ ] **Шаг 1: починить сборку пробы**

В `spike/Sources/spike/main.swift` заменить `footprint.area()` на `footprint.area` (свойство, а не метод). Собрать: `cd spike && swift build`. Ожидается `Build complete`.

- [ ] **Шаг 2: получить первые STL**

Запустить `swift run spike`. Ожидается три файла в `spike/out/` (`01-plain.stl`, `02-rounded.stl`, `03-ornament.stl`), у каждого статус «ок», в выводе — число треугольников и время этапов.

- [ ] **Шаг 3: получить изображения и посмотреть на них**

Выполнить `/Applications/BambuStudio.app/Contents/MacOS/BambuStudio spike/out/03-ornament.stl --arrange 1 --export-png 0 --camera-view 0 --outputdir spike/out`. Если CLI не рендерит без графического сеанса, отрендерить STL через Blender без интерфейса (`/Applications/Blender.app/Contents/MacOS/Blender -b --python <скрипт>`). Открыть полученные изображения и оценить форму глазами.

- [ ] **Шаг 4: добавить альтернативные методы и сравнить**

Добавить в пробу ещё два варианта тела буквы и прогнать все три:
- «Террасы»: объединение `letter.offset(amount: -d_i).extrude(height: z_i)` для 12 уровней профиля четверти окружности, затем `smoothOut(minSharpAngle: 60)` и `refine(tolerance:)`.
- «Уровневое множество»: `Manifold.levelSet` с точной функцией расстояния до контура и профилем скругления, шаг сетки 0,5 мм.

- [ ] **Шаг 5: проверить файлы в Bambu Studio**

Для каждого варианта выполнить `--info`, затем `--slice 0 --export-3mf sliced.3mf --outputdir spike/out`. Ожидается код возврата 0 и отсутствие сообщений о необходимости починки модели.

- [ ] **Шаг 6: записать вердикт**

Создать `docs/spike-rounding.md` с таблицей: метод, достигнутый радиус (цель 8 мм ±15%), равномерность скругления по контуру (на глаз), поведение при радиусе больше половины толщины штриба (полностью купольная буква), число треугольников, время сборки, статус Manifold, результат в Bambu Studio. Выбрать метод. Если ни один не проходит по критериям — записать это и остановиться: дальше нужен разговор с пользователем о переходе на карту высот.

- [ ] **Шаг 7: зафиксировать**

Добавить в `.gitignore` строки `spike/` и `.build/`. Сделать коммит `docs/spike-rounding.md` и `.gitignore`.

---

### Задача 2: каркас пакета, векторы, контуры шрифта

**Файлы:**
- Создать: `Package.swift`, `Sources/BubwordsCore/Geometry/Vec.swift`, `Sources/BubwordsCore/Geometry/TriangleMesh.swift`, `Sources/BubwordsCore/Fonts/FontRef.swift`, `Sources/BubwordsCore/Fonts/GlyphOutline.swift`
- Тесты: `Tests/BubwordsCoreTests/GlyphOutlineTests.swift`, `Tests/BubwordsCoreTests/TriangleMeshTests.swift`

**Интерфейсы:**
- Потребляет: ничего.
- Выдаёт:
  - `public struct Vec2: Hashable, Sendable, Codable { public var x, y: Double; public init(x: Double, y: Double) }`
  - `public struct Vec3: Hashable, Sendable, Codable { public var x, y, z: Double; public init(x: Double, y: Double, z: Double) }`
  - `public struct Rect2: Hashable, Sendable, Codable { public var min, max: Vec2; public var width, height, center: Vec2 }`
  - `public struct TriangleMesh: Sendable { public let vertices: [Vec3]; public let indices: [UInt32] }` (индексы по три на треугольник)
  - `public struct SolidStats: Sendable, Equatable { public let vertexCount, triangleCount: Int; public let volumeMM3: Double; public let bounds: (min: Vec3, max: Vec3); public let isClosed: Bool }`
  - `public func solidStats(_ mesh: TriangleMesh) -> SolidStats` — объём через сумму знаковых тетраэдров; `isClosed` — каждое направленное ребро встречается ровно один раз и имеет встречное.
  - `public struct FontRef: Codable, Hashable, Sendable { public var postScriptName: String; public var fileURL: URL? }`
  - `public enum FontError: Error, Equatable { case fontNotFound(String); case glyphUnavailable(Character) }`
  - `public func registerFont(at url: URL) throws -> FontRef` — регистрация файла шрифта в процессе (`CTFontManagerRegisterFontsForURL`, scope `.process`).
  - `public struct GlyphOutline: Sendable, Equatable { public let contours: [[Vec2]]; public let bounds: Rect2 }` — миллиметры, базовая линия y = 0, начало координат — начало глифа.
  - `public struct ShapedGlyph: Sendable, Equatable { public let character: Character; public let glyph: CGGlyph; public let origin: Vec2 }`
  - `public func glyphOutline(glyph: CGGlyph, font: FontRef, capHeightMM: Double, chordToleranceMM: Double = 0.02) throws -> GlyphOutline`
  - `public func shape(text: String, font: FontRef, capHeightMM: Double, letterSpacingMM: Double = 0) throws -> [ShapedGlyph]` — раскладка через `CTLine` (кернинг и кириллица работают без ручной таблицы).

- [ ] **Шаг 1: создать манифест с первой целью**

`Package.swift` с целью `BubwordsCore` и тестовой целью `BubwordsCoreTests`. Зависимость `manifold-swift` уже объявлена, но ни одна цель её пока не использует: цель `BubwordsGeometry` (с `.interoperabilityMode(.Cxx)`), `bubwords-cli` и `BubwordsApp` добавляются в манифест в Задачах 4 и 11, когда появляются их исходники. Зависимость: `.package(url: "https://github.com/tomasf/manifold-swift.git", exact: "1.2.1")`.

- [ ] **Шаг 2: написать падающие тесты на контуры**

`GlyphOutlineTests`:
- `testLetterBHasThreeContours`: «B», `ArialRoundedMTBold`, высота 70 → `contours.count == 3`, в каждом контуре не меньше 4 точек, дублирующейся замыкающей точки нет.
- `testOutlineHeightMatchesCapHeight`: `bounds.height` в пределах 70 ± 0,5 мм, `bounds.min.y` в пределах 0 ± 0,5.
- `testChordToleranceLimitsPointCount`: «O» при допуске 0,02 мм даёт не больше 400 точек на контур, а площадь отличается от площади при допуске 0,001 мм не больше чем на 0,5%.
- `testCyrillicHolesAndPunctuation`: «Б», «Ю», «Ы», «8», «!» дают непустые контуры; пробел даёт пустой контур.
- `testUnknownFontThrows`: `FontRef(postScriptName: "NoSuchFont", fileURL: nil)` → `FontError.fontNotFound`.
- `testRegisteredFontFileMatchesSystemFont`: копия `/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf` во временный каталог, `registerFont(at:)` → контур «B» совпадает с системным по площади в пределах 0,01%.

`TriangleMeshTests`:
- `testCubeStats`: куб 10×10×10 → 12 треугольников, объём 1000 ± 0,001, `isClosed == true`.
- `testOpenMeshIsNotClosed`: куб без одной грани → `isClosed == false`.

- [ ] **Шаг 3: убедиться, что тесты падают**

`swift test`. Ожидается ошибка компиляции (типов ещё нет).

- [ ] **Шаг 4: реализовать `Vec.swift`, `TriangleMesh.swift`, `FontRef.swift`, `GlyphOutline.swift`**

Разбиение кривых — адаптивное: рекурсивно делить кривую Безье, пока расстояние от контрольных точек до хорды не станет меньше допуска. Раскладка: `NSAttributedString` с шрифтом → `CTLineCreateWithAttributedString` → `CTRunGetPositions` и `CTRunGetGlyphs`; `letterSpacingMM` добавляется к X каждой следующей буквы. Масштаб: `capHeightMM / CTFontGetCapHeight`.

- [ ] **Шаг 5: прогнать тесты**

`swift test`. Ожидается: все тесты проходят.

- [ ] **Шаг 6: коммит**

`git add Package.swift Sources/BubwordsCore Tests/BubwordsCoreTests && git commit -m "feat: контуры шрифта и базовые типы геометрии"`.

---

### Задача 3: трассировка орнаментов (SVG и PNG → контуры)

**Файлы:**
- Создать: `Sources/BubwordsCore/Ornaments/OrnamentShape.swift`, `Sources/BubwordsCore/Ornaments/OrnamentTracer.swift`
- Тесты: `Tests/BubwordsCoreTests/OrnamentTracerTests.swift`, ресурс `Tests/BubwordsCoreTests/Fixtures/turtle.svg` (Twemoji `1f422`)

**Интерфейсы:**
- Потребляет: `Vec2`, `Rect2` из Задачи 2.
- Выдаёт:
  - `public struct OrnamentShape: Sendable, Equatable { public let contours: [[Vec2]]; public let bounds: Rect2 }` — координаты в миллиметрах, центр в начале координат, Y вверх.
  - `public func transformed(_ shape: OrnamentShape, sizeMM: Double, rotationDegrees: Double, mirrored: Bool, center: Vec2) -> OrnamentShape` — `sizeMM` задаёт больший габарит.
  - `public enum OrnamentSource: Sendable { case svg(Data); case raster(CGImage) }`
  - `public struct TraceOptions: Sendable, Equatable { public var pixelSizeMM: Double = 0.1; public var maxPixels: Int = 2048; public var threshold: Double = 0.5; public var simplifyMM: Double = 0.04; public var minAreaMM2: Double = 0.3 }`
  - `public enum TraceError: Error, Equatable { case unreadableImage; case emptyResult }`
  - `public func traceOrnament(_ source: OrnamentSource, options: TraceOptions = .init()) throws -> OrnamentShape`

- [ ] **Шаг 1: положить тестовый SVG и написать падающие тесты**

Тесты:
- `testFilledCircleArea`: круг радиусом 5 мм на прозрачном фоне → один контур, площадь в пределах 2% от π·25, габариты 10 ± 0,2 мм.
- `testRingKeepsHole`: кольцо (внешний 5 мм, внутренний 3 мм) → два контура; площадь с заполнением `evenOdd` равна π(25 − 9) в пределах 3% (площадь считается в тесте через `OrnamentShape.area`).
- `testTwemojiTurtleIsTraced`: `Fixtures/turtle.svg` → непустой результат, габариты по обеим осям в пределах 36 ± 1 (viewBox 36×36).
- `testThinStrokeSurvives`: полоса длиной 20 мм и шириной 1,5 мм → площадь 30 мм² в пределах 10%.
- `testSpecksAreDropped`: круг 0,05 мм² рядом с основной фигурой → в контурах отсутствует.
- `testOpaqueImageUsesLuminance`: чёрный круг на белом фоне без альфа-канала → один контур.
- `testTransformScalesRotatesAndMirrors`: квадрат 10×10, `sizeMM: 20` → габариты 20×20; поворот на 45° → габариты ≈ 28,28; зеркало асимметричной фигуры меняет знак X.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test --filter OrnamentTracerTests`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать трассировку**

Растеризация: SVG — `NSImage(data:)`; рисовать в `CGContext` с прозрачным фоном, размер в пикселях = габарит / `pixelSizeMM`, но не больше `maxPixels` по большей стороне (тогда шаг пикселя пересчитывается). Маска: альфа-канал, если он есть, иначе инвертированная яркость. Контуры: marching squares с линейной интерполяцией по порогу, седловые случаи разрешаются так, чтобы петли не самопересекались. Затем: перевод в миллиметры, отражение Y, упрощение Дугласа — Пекера с допуском `simplifyMM`, удаление петель площадью меньше `minAreaMM2`, центрирование.

- [ ] **Шаг 4: прогнать тесты**

`swift test --filter OrnamentTracerTests`. Ожидается: проходят.

- [ ] **Шаг 5: коммит**

`git commit -m "feat: трассировка орнаментов из SVG и PNG"`.

---

### Задача 4: тело буквы со скруглением, STL и CLI

Первая задача, после которой можно напечатать букву.

**Файлы:**
- Создать: `Sources/BubwordsGeometry/ManifoldVectors.swift`, `Sources/BubwordsGeometry/LetterBody.swift`, `Sources/BubwordsCore/Export/STLWriter.swift`, `Sources/bubwords-cli/main.swift`
- Тесты: `Tests/BubwordsGeometryTests/LetterBodyTests.swift`, `Tests/BubwordsCoreTests/STLWriterTests.swift`

**Интерфейсы:**
- Потребляет: `GlyphOutline`, `TriangleMesh`, `solidStats` (Задача 2); метод скругления из `docs/spike-rounding.md` (Задача 1).
- Выдаёт:
  - `public struct LetterShape: Sendable, Equatable, Codable { public var capHeightMM: Double = 70; public var thicknessMM: Double = 22; public var roundnessMM: Double = 8; public var bottomChamferMM: Double = 0 }`
  - `public enum GeometryError: Error, Equatable { case emptyOutline; case notManifold; case invalidParameters(String) }`
  - `public func letterSection(_ outline: GlyphOutline, fillRule: CrossSection<Vec2>.FillRule = .nonZero) throws -> CrossSection<Vec2>` — сечение буквы.
  - `public func makeLetterBody(_ outline: GlyphOutline, shape: LetterShape) throws -> TriangleMesh`
  - `public func writeSTL(_ mesh: TriangleMesh, to url: URL) throws` — бинарный STL.
  - `public func readSTL(_ url: URL) throws -> TriangleMesh`
  - CLI: `bubwords-cli letter <символ> --font <имя> --height <мм> --thickness <мм> --roundness <мм> --out <путь.stl>`.

- [ ] **Шаг 1: написать падающие тесты**

`LetterBodyTests` (C++ interop):
- `testBodyIsClosedAndManifold`: «B» → `solidStats(mesh).isClosed == true`, а `makeLetterBody` не бросает `GeometryError.notManifold`.
- `testBodyBoundsMatchOutline`: X и Y габариты равны габаритам контура ± 0,05 мм; Z от 0 до `thicknessMM` ± 0,01.
- `testZeroRoundnessGivesPrism`: `roundnessMM: 0` → объём равен площади сечения × толщина в пределах 0,5%.
- `testRoundnessRemovesMaterial`: при `roundnessMM: 8` объём меньше, чем при 0, и больше половины призмы.
- `testBottomIsFlat`: все вершины с z < 0,01 лежат на z = 0; ни одна грань не уходит ниже z = −0,001.
- `testFullDomeHasNoFlatTop`: при радиусе больше половины толщины штриба плоских верхних граней нет (ни одного треугольника с нормалью строго +Z площадью больше 1 мм²), тело замкнуто.
- `testOverlappingContoursStayOneSolid`: два пересекающихся кольца, поданных как один контур с пересечением → `letterSection` даёт площадь объединения в пределах 0,5%, тело замкнуто.
- `testSeveralFonts`: «Б» в `ArialRoundedMTBold`, `Arial-BoldMT`, `Helvetica-Bold` — все тела замкнуты, габариты по Z равны толщине.
- `testEmptyOutlineThrows`: пустой контур → `GeometryError.emptyOutline`.
- `testNegativeRoundnessThrows`: `roundnessMM: -1` → `GeometryError.invalidParameters`.

`STLWriterTests`:
- `testRoundTrip`: запись и чтение куба → те же 12 треугольников и объём в пределах 0,01%.
- `testBinaryHeader`: файл начинается с 80 байт заголовка, дальше `UInt32` — число треугольников, размер файла = 84 + 50 × N.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать тело буквы и STL**

`ManifoldVectors.swift`: `extension Vec2: Vector2 {}` и `extension Vec3: Vector3 {}` — типы из `BubwordsCore` начинают соответствовать протоколам `Manifold3D`, поэтому в геометрии используются те же `Vec2`/`Vec3`, что и во всём приложении. `LetterBody.swift`: сечение с заполнением `nonZero`, выдавливание на `thicknessMM`, скругление выбранным в Задаче 1 методом, проверка статуса Manifold (при ошибке — `GeometryError.notManifold`), выдача `TriangleMesh` через `meshGL()`. `STLWriter.swift`: бинарная запись с нормалью грани; чтение — разбор 80 байт заголовка, счётчика и записей по 50 байт. В `Package.swift` на этом шаге добавляются цели `BubwordsGeometry` и `bubwords-cli`.

- [ ] **Шаг 4: реализовать CLI**

`bubwords-cli` разбирает аргументы, строит тело и пишет STL; при ошибке печатает сообщение на русском и завершается с кодом 1.

- [ ] **Шаг 5: прогнать тесты и собрать букву**

`swift test`. Затем `swift run bubwords-cli letter B --font ArialRoundedMTBold --height 70 --thickness 22 --roundness 8 --out out/B.stl`.

- [ ] **Шаг 6: проверить в Bambu Studio**

`BambuStudio out/B.stl --info` → код 0. Затем `--slice 0 --export-3mf out/B-sliced.3mf --outputdir out` → код 0, без сообщений о починке.

- [ ] **Шаг 7: коммит**

`git commit -m "feat: тело буквы со скруглением, экспорт STL и CLI"`.

---

### Задача 5: рельеф на букве

**Файлы:**
- Создать: `Sources/BubwordsGeometry/Relief.swift`
- Тесты: `Tests/BubwordsGeometryTests/ReliefTests.swift`

**Интерфейсы:**
- Потребляет: `makeLetterBody` и `letterSection` (Задача 4), `OrnamentShape.transformed` (Задача 3).
- Выдаёт:
  - `public struct OrnamentPlacement: Sendable, Equatable, Codable { public var center: Vec2; public var sizeMM: Double; public var rotationDegrees: Double = 0; public var mirrored: Bool = false }` — `center` задаётся относительно центра габаритов буквы.
  - `public struct ReliefSpec: Sendable, Equatable, Codable { public enum Mode: String, Codable, Sendable { case emboss, deboss }; public var mode: Mode = .emboss; public var depthMM: Double = 2.5; public var softnessMM: Double = 1.0; public var edgeMarginMM: Double = 3.0 }`
  - `public func ornamentFootprint(outline: GlyphOutline, ornament: OrnamentShape, placement: OrnamentPlacement, relief: ReliefSpec) throws -> CrossSection<Vec2>` — орнамент, обрезанный по `letter.offset(amount: -edgeMarginMM)`.
  - `public func applyRelief(body: TriangleMesh, footprint: CrossSection<Vec2>, thicknessMM: Double, relief: ReliefSpec) throws -> TriangleMesh`

- [ ] **Шаг 1: написать падающие тесты**

- `testEmbossRaisesAndAddsVolume`: выпуклый рельеф 2,5 мм на «B» → объём больше тела, `bounds.max.z` = толщина + 2,5 ± 0,1.
- `testDebossLowersAndRemovesVolume`: вдавленный рельеф → объём меньше тела, `bounds.max.z` = толщина ± 0,01, `bounds.min.z` = 0.
- `testReliefStaysInsideMargin`: срез результата на высоте `thickness + depth/2` целиком лежит внутри `letter.offset(amount: -edgeMarginMM)`.
- `testReliefFollowsDome`: при `roundnessMM: 8` верх рельефа у края буквы ниже, чем у центра, на 3–9 мм.
- `testZeroDepthIsNoOp`: `depthMM: 0` → объём равен объёму тела в пределах 0,01%.
- `testFootprintIsClippedToLetter`: орнамент размером больше буквы → площадь следа не больше площади `letter.offset(-margin)`, непустая.
- `testSoftnessRoundsReliefEdges`: при `softnessMM: 1` нет вертикальных стенок высотой больше 0,3 мм на границе рельефа (проверка по нормалям граней: доля граней с горизонтальной нормалью в верхней зоне меньше 1%).
- `testResultStaysClosed`: результат замкнут (`isClosed`), `applyRelief` не бросает `GeometryError.notManifold`.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test --filter ReliefTests`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать рельеф**

Выпуклый: колонка `footprint.extrude(height: thickness + depth + 10)` пересекается с телом, сдвинутым вверх на `depthMM`; результат объединяется с телом. Вдавленный: колонка пересекается с телом, сдвинутым вниз на `depthMM`; результат вычитается из тела. Смягчение краёв рельефа — `refine(edgeLength: softnessMM)` + `smoothOut` + `refine(tolerance:)` по методу из Задачи 1; при `softnessMM == 0` смягчение не применяется. Колонка заведомо выше тела, чтобы не было совпадающих плоскостей.

- [ ] **Шаг 4: прогнать тесты**

`swift test --filter ReliefTests`. Ожидается: проходят.

- [ ] **Шаг 5: проверить визуально**

Расширить CLI командой `ornament <файл.svg> --size <мм> --depth <мм> --mode emboss|deboss`; собрать «B» с черепахой, получить изображение через Bambu Studio CLI или Blender, посмотреть глазами.

- [ ] **Шаг 6: коммит**

`git commit -m "feat: выпуклый и вдавленный рельеф на букве"`.

---

### Задача 6: слово целиком, раскладка и размещение на столе

**Файлы:**
- Создать: `Sources/BubwordsCore/Model/WordLayout.swift`, `Sources/BubwordsCore/Model/Project.swift`, `Sources/BubwordsGeometry/WordBuilder.swift`
- Тесты: `Tests/BubwordsCoreTests/WordLayoutTests.swift`, `Tests/BubwordsGeometryTests/WordBuilderTests.swift`

**Интерфейсы:**
- Потребляет: `shape(text:font:capHeightMM:letterSpacingMM:)`, `glyphOutline` (Задача 2); `makeLetterBody`, `applyRelief` (Задачи 4, 5); `traceOrnament` (Задача 3).
- Выдаёт:
  - `public struct Plate: Sendable, Equatable, Codable { public var widthMM: Double = 256; public var depthMM: Double = 256; public var heightMM: Double = 256; public static let bambuP1S = Plate() }`
  - `public struct Project: Sendable, Equatable, Codable { public var text: String; public var font: FontRef; public var shape: LetterShape; public var letterSpacingMM: Double = 0; public var relief: ReliefSpec = .init(); public var ornaments: [Int: OrnamentPlacement] = [:]; public var ornamentIDs: [Int: String] = [:]; public var fitToPlate: Bool = false }` — `ornamentIDs` хранит идентификатор из библиотеки или путь к файлу; `ornaments[i]` — положение на i-й букве.
  - `public struct LetterPlacement: Sendable, Equatable { public let index: Int; public let character: Character; public let origin: Vec2; public let bounds: Rect2 }` — координаты на столе.
  - `public struct WordLayout: Sendable, Equatable { public let letters: [LetterPlacement]; public let bounds: Rect2; public let scale: Double }`
  - `public func layoutWord(_ project: Project) throws -> WordLayout` — центрирует слово на столе; при `fitToPlate` масштабирует так, чтобы слово влезло с полями по 10 мм.
  - `public struct WordBuild: Sendable { public let mesh: TriangleMesh; public let letterMeshes: [TriangleMesh]; public let layout: WordLayout; public let stats: SolidStats }`
  - `public func buildWord(_ project: Project, ornamentResolver: (String) throws -> OrnamentShape) throws -> WordBuild` — `ornamentResolver` отдаёт форму орнамента по идентификатору (библиотека или файл); буквы собираются в отдельные тела и объединяются в один `TriangleMesh`.

- [ ] **Шаг 1: написать падающие тесты**

`WordLayoutTests`:
- `testLettersAdvance`: «АБ» → `letters[1].origin.x > letters[0].origin.x + letters[0].bounds.width * 0.5`, буквы не пересекаются по X.
- `testKerningIsNotLost`: ширина «AV» не больше суммы ширин «A» и «V» по отдельности.
- `testLetterSpacing`: `letterSpacingMM: 5` увеличивает расстояние между началами соседних букв ровно на 5 мм.
- `testWordIsCenteredOnPlate`: габариты «ТЕСТ» симметричны относительно начала координат ± 0,01.
- `testFitToPlateScalesDown`: слово шире 236 мм при `fitToPlate: true` → `bounds.width <= 236`, `scale < 1`; при `false` — `scale == 1`.
- `testSpacesProduceNoLetter`: «А Б» → две буквы, индексы 0 и 2.
- `testEmptyTextThrows`.

`WordBuilderTests`:
- `testCyrillicWordBuildsClosed`: «СЛОВО» → `stats.isClosed == true`, число тел `letterMeshes.count == 5`.
- `testEachLetterGetsOwnOrnament`: «О О» с разными орнаментами на индексах 0 и 2 → объёмы букв различаются больше чем на 1%.
- `testSameOrnamentOnDifferentLettersIsIdentical`: одинаковый орнамент на индексах 0 и 2 → объёмы равны в пределах 0,01%.
- `testWordBoundsFitPlate`: габариты «ТЕСТ» при высоте 70 мм лежат в пределах ±128 мм по X и Y, Z от 0 до толщины.
- `testTooWideWordThrowsOrWarns`: 12 букв по 70 мм при `fitToPlate: false` → `layout.bounds.width > 256`, сборка возвращает результат, а предупреждение появляется в Задаче 8.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать раскладку и сборку**

`WordLayout.swift`: раскладка через `shape`, габариты каждой буквы, центрирование, масштаб при `fitToPlate`. `Project.swift`: модель с `Codable`. `WordBuilder.swift`: для каждой буквы — контур, тело, след орнамента (если задан), рельеф, перенос на место; итог — объединение тел. Проверка статуса Manifold на итоге.

- [ ] **Шаг 4: прогнать тесты**

`swift test`. Ожидается: проходят.

- [ ] **Шаг 5: расширить CLI**

Команда `word <текст> --ornament <индекс>=<файл.svg> ... --out <путь.stl>`; без орнаментов на неуказанных буквах.

- [ ] **Шаг 6: коммит**

`git commit -m "feat: сборка слова с орнаментами по буквам"`.

---

### Задача 7: экспорт 3MF и открытие в Bambu Studio

**Файлы:**
- Создать: `Sources/BubwordsCore/Export/ThreeMFWriter.swift`, `Sources/BubwordsCore/Export/BambuStudio.swift`
- Тесты: `Tests/BubwordsCoreTests/ThreeMFWriterTests.swift`

**Интерфейсы:**
- Потребляет: `TriangleMesh` (Задача 2).
- Выдаёт:
  - `public func writeThreeMF(_ mesh: TriangleMesh, to url: URL, objectName: String) throws`
  - `public func readThreeMF(_ url: URL) throws -> TriangleMesh`
  - `public enum BambuStudio { public static var isInstalled: Bool; public static func open(_ url: URL) throws; public static func inspect(_ url: URL) throws -> String }` — `open` вызывает `NSWorkspace.shared.open`; `inspect` запускает CLI с `--info` и возвращает вывод.

- [ ] **Шаг 1: написать падающие тесты**

- `testArchiveLayout`: файл открывается как ZIP и содержит `[Content_Types].xml`, `_rels/.rels`, `3D/3dmodel.model`.
- `testModelUnitsAreMillimeters`: в `3dmodel.model` атрибут `unit="millimeter"`.
- `testRoundTrip`: запись и чтение куба → те же 12 треугольников и объём.
- `testObjectNameIsStored`: имя объекта есть в XML.
- `testVerticesAreFinite`: у тела буквы нет NaN и бесконечностей.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test --filter ThreeMFWriterTests`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать 3MF**

Писать ZIP без сжатия (stored) с CRC32 — собственной реализацией, без запуска внешних процессов. Модель: один объект, `unit="millimeter"`, вершины и треугольники. Чтение — разбор ZIP и XML для тестов и импорта.

- [ ] **Шаг 4: прогнать тесты**

`swift test --filter ThreeMFWriterTests`. Ожидается: проходят.

- [ ] **Шаг 5: проверить в Bambu Studio**

Собрать «СЛОВО» в 3MF, выполнить `--info` (код 0), затем открыть файл в Bambu Studio вручную и убедиться, что буквы загрузились отдельными телами без починки.

- [ ] **Шаг 6: коммит**

`git commit -m "feat: экспорт 3MF и открытие в Bambu Studio"`.

---

### Задача 8: проверки перед печатью

**Файлы:**
- Создать: `Sources/BubwordsCore/Checks/Printability.swift`
- Тесты: `Tests/BubwordsCoreTests/PrintabilityTests.swift`

**Интерфейсы:**
- Потребляет: `Project`, `WordLayout` (Задача 6), `OrnamentShape` (Задача 3), `Plate`.
- Выдаёт:
  - `public enum PrintWarning: Sendable, Equatable { case doesNotFitPlate(needed: Vec2, plate: Vec2); case tooTall(neededMM: Double, limitMM: Double); case ornamentEmpty(letterIndex: Int); case ornamentThinFeatures(letterIndex: Int, minWidthMM: Double); case ornamentOutsideLetter(letterIndex: Int); case reliefShallow(letterIndex: Int, depthMM: Double); case strokeTooThin(letterIndex: Int, minStrokeMM: Double) }`
  - `public struct PrintabilityLimits: Sendable, Equatable { public var nozzleMM: Double = 0.4; public var minFeatureMM: Double = 1.2; public var minReliefDepthMM: Double = 0.4 }`
  - `public func printabilityWarnings(project: Project, layout: WordLayout, outlines: [GlyphOutline], ornaments: [Int: OrnamentShape], footprints: [Int: [[Vec2]]], limits: PrintabilityLimits = .init()) -> [PrintWarning]`
  - Сообщения для интерфейса: `public func message(for warning: PrintWarning) -> String` — на русском.

- [ ] **Шаг 1: написать падающие тесты**

- `testWideWordWarns`: слово шире стола → `doesNotFitPlate` с верными числами.
- `testTallLetterWarns`: толщина 300 мм → `tooTall`.
- `testEmptyOrnamentWarns`: орнамент целиком за пределами буквы → `ornamentEmpty`.
- `testThinOrnamentWarns`: орнамент из линий 0,6 мм → `ornamentThinFeatures`; из линий 2 мм — предупреждения нет.
- `testOrnamentOutsideLetterWarns`: орнамент выступает за контур буквы → `ornamentOutsideLetter`.
- `testShallowReliefWarns`: `depthMM: 0,2` → `reliefShallow`; 2,5 мм — нет.
- `testMessagesAreRussianAndNonEmpty`: у каждого варианта сообщение непустое и содержит кириллицу.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test --filter PrintabilityTests`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать проверки**

Тонкие детали: сравнить площадь следа с площадью следа, сжатого на `minFeatureMM / 2`; если сжатая площадь меньше 30% исходной — предупреждение. Тонкий штриб буквы: площадь контура, сжатого на `minFeatureMM / 2`, меньше 30% площади контура. Проверки орнамента снаружи: доля площади орнамента, попавшая в букву, меньше 99%.

- [ ] **Шаг 4: прогнать тесты**

`swift test --filter PrintabilityTests`. Ожидается: проходят.

- [ ] **Шаг 5: коммит**

`git commit -m "feat: предупреждения о пригодности к печати"`.

---

### Задача 9: процедурные узоры

**Файлы:**
- Создать: `Sources/BubwordsCore/Ornaments/PatternOrnaments.swift`
- Тесты: `Tests/BubwordsCoreTests/PatternOrnamentsTests.swift`

**Интерфейсы:**
- Потребляет: `OrnamentShape` (Задача 3).
- Выдаёт:
  - `public enum PatternKind: String, CaseIterable, Sendable, Codable { case waves, stripes, dots, honeycomb, stars, hearts }`
  - `public func patternOrnament(_ kind: PatternKind, sizeMM: Double = 100, seed: UInt64 = 0) -> OrnamentShape` — бесшовный узор в квадрате `sizeMM × sizeMM` с центром в начале координат.

- [ ] **Шаг 1: написать падающие тесты**

- `testAllKindsAreNonEmpty`: каждый вид даёт непустой `OrnamentShape`.
- `testBoundsAreSquare`: габариты равны `sizeMM` ± 0,01 по обеим осям, центр в начале координат.
- `testDeterministic`: одинаковый `seed` → равные контуры; разные `seed` для `dots` → разные.
- `testStripesCoverHalfArea`: `stripes` — площадь в пределах 45–55% квадрата.
- `testHoneycombHasHoles`: у `honeycomb` число контуров больше числа ячеек.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test --filter PatternOrnamentsTests`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать узоры**

`waves` — полосы с синусоидальной кромкой; `stripes` — параллельные полосы; `dots` — круги по сетке со случайным радиусом; `honeycomb` — шестиугольные кольца; `stars` — пятиконечные звёзды; `hearts` — сердца. Всё — простые полигоны на чистом Swift, без Manifold.

- [ ] **Шаг 4: прогнать тесты**

`swift test --filter PatternOrnamentsTests`. Ожидается: проходят.

- [ ] **Шаг 5: коммит**

`git commit -m "feat: процедурные узоры"`.

---

### Задача 10: встроенная библиотека орнаментов

**Файлы:**
- Создать: `Scripts/fetch-ornaments.sh`, `Sources/BubwordsCore/Ornaments/OrnamentLibrary.swift`, `Sources/BubwordsCore/Resources/Ornaments/index.json`, `Sources/BubwordsCore/Resources/Ornaments/LICENSE-twemoji.txt`
- Тесты: `Tests/BubwordsCoreTests/OrnamentLibraryTests.swift`

**Интерфейсы:**
- Потребляет: `traceOrnament` (Задача 3), `patternOrnament` (Задача 9), `OrnamentShape`.
- Выдаёт:
  - `public struct OrnamentItem: Sendable, Equatable, Identifiable { public let id: String; public let name: String; public let category: OrnamentCategory; public let kind: Kind; public enum Kind: Sendable, Equatable { case bundledSVG(String); case pattern(PatternKind) } }`
  - `public enum OrnamentCategory: String, CaseIterable, Sendable, Codable { case animals, plants, space, transport, food, sport, symbols, patterns }`
  - `public struct OrnamentLibrary: Sendable { public init(); public func items(in category: OrnamentCategory?) -> [OrnamentItem]; public func item(id: String) -> OrnamentItem?; public func shape(id: String) throws -> OrnamentShape; public func importFile(at url: URL) throws -> OrnamentItem }`
  - Формат `index.json`: массив объектов `{ "id": "turtle", "name": "Черепаха", "category": "animals", "file": "turtle.svg" }`.
  - `shape(id:)` кэширует результаты; `importFile` добавляет пользовательский файл в библиотеку на время работы.

- [ ] **Шаг 1: подготовить список и скрипт загрузки**

Список на 60–80 позиций: животные, растения, космос, транспорт, еда, спорт, символы. `Scripts/fetch-ornaments.sh` скачивает SVG из `https://raw.githubusercontent.com/jdecked/twemoji/main/assets/svg/<код>.svg` по списку кодов в `index.json` и кладёт текст лицензии CC-BY 4.0 в `LICENSE-twemoji.txt`.

- [ ] **Шаг 2: написать падающие тесты**

- `testIndexLoads`: `OrnamentLibrary()` содержит не меньше 60 элементов, у каждого непустое русское имя и существующая категория.
- `testEveryItemResolvesToShape`: для каждого `id` `shape(id:)` возвращает непустой `OrnamentShape`.
- `testCategoriesArePopulated`: в каждой категории, кроме `patterns`, не меньше 5 элементов; в `patterns` — все шесть узоров.
- `testLicenseFileIsPresent`: `LICENSE-twemoji.txt` читается из ресурсов и содержит «Creative Commons Attribution 4.0».
- `testUnknownIDThrows`.
- `testImportFileAddsItem`: временный SVG-файл → `importFile` возвращает элемент, `shape(id:)` даёт непустую форму.

- [ ] **Шаг 3: убедиться, что тесты падают**

`swift test --filter OrnamentLibraryTests`. Ожидается ошибка компиляции.

- [ ] **Шаг 4: реализовать библиотеку**

Ресурсы подключаются в `Package.swift`: `.copy("Resources/Ornaments")`, доступ через `Bundle.module`. Категория `patterns` собирается из `PatternKind`.

- [ ] **Шаг 5: прогнать тесты**

`swift test --filter OrnamentLibraryTests`. Ожидается: проходят.

- [ ] **Шаг 6: коммит**

`git commit -m "feat: встроенная библиотека орнаментов"`.

---

### Задача 11: приложение — редактор, 3D-превью, проект

**Файлы:**
- Создать: `Sources/BubwordsApp/BubwordsApp.swift`, `Sources/BubwordsApp/Editor/EditorModel.swift`, `EditorView.swift`, `WordPanel.swift`, `LettersPanel.swift`, `InspectorPanel.swift`, `Preview3DView.swift`, `ProjectDocument.swift`, `Sources/BubwordsCore/Export/MeshNormals.swift`
- Тесты: `Tests/BubwordsCoreTests/ProjectDocumentTests.swift`, `Tests/BubwordsCoreTests/MeshNormalsTests.swift`

**Интерфейсы:**
- Потребляет: `Project`, `buildWord`, `printabilityWarnings`, `OrnamentLibrary`, `writeSTL`, `writeThreeMF`, `BambuStudio`.
- Выдаёт:
  - `@MainActor @Observable public final class EditorModel { public var project: Project; public private(set) var preview: TriangleMesh?; public private(set) var warnings: [PrintWarning]; public private(set) var isBuilding: Bool; public func update(_ mutate: (inout Project) -> Void); public func rebuild(); public func export(to url: URL, format: ExportFormat) throws }`
  - `public enum ExportFormat: String, CaseIterable { case stl, threeMF }`
  - `public struct ProjectDocument: FileDocument` — JSON, тип `com.bubwords.project`.
  - `public func vertexNormals(_ mesh: TriangleMesh, creaseAngleDegrees: Double = 40) -> (positions: [Vec3], normals: [Vec3], indices: [UInt32])` — вершины разбиваются по группам граней с учётом порога излома.
  - `Preview3DView` — `NSViewRepresentable` поверх `SCNView`: геометрия из `vertexNormals`, материал матовый (жёлтый, как на образце), стол 256×256 с сеткой, камера с вращением, переключение «3D / сверху».

- [ ] **Шаг 1: написать падающие тесты**

`ProjectDocumentTests`:
- `testProjectRoundTrip`: `Project` с орнаментами на трёх буквах кодируется в JSON и декодируется без потерь.
- `testUndoSnapshotRestoresState`: снимок `Project` до изменения и после — разные; восстановление снимка возвращает исходное состояние.
- `testInvalidJSONThrows`.

`MeshNormalsTests`:
- `testCubeNormalsAreAxisAligned`: у куба нормали граней — единичные векторы, параллельные осям; вершины на рёбрах разбиты (число вершин больше 8).
- `testSmoothSphereHasSharedNormals`: у сферы с мелкой сеткой число вершин близко к числу исходных (гладкие группы), нормали единичные.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать модель редактора и документ**

`EditorModel.update` меняет проект и ставит пересборку в очередь; `rebuild` вызывает `buildWord` и `printabilityWarnings` в фоновой задаче, результат публикуется на главном акторе. Отмена — `UndoManager` со снимками `Project` (проверяется тестом на чистом слое).

- [ ] **Шаг 4: реализовать экран и превью**

`EditorView` — `NavigationSplitView`: слева `WordPanel` (текст, выбор шрифта из системных плюс кнопка «Загрузить шрифт…» через `registerFont`, ползунки высоты, толщины, скругления, межбуквенного расстояния) и `LettersPanel` (список букв с миниатюрами орнаментов); в центре `Preview3DView`; справа `InspectorPanel` (режим рельефа, глубина, смягчение, отступ); внизу панель экспорта и список предупреждений на русском. В `Package.swift` на этом шаге добавляется цель `BubwordsApp` (исполняемая, SwiftUI, зависит от `BubwordsCore` и `BubwordsGeometry`, но не импортирует `Manifold3D`).

- [ ] **Шаг 5: прогнать тесты и запустить приложение**

`swift test`, затем `swift run BubwordsApp`. Ввести «ТЕСТ», выбрать шрифт, убедиться, что превью обновляется, предупреждения показываются, проект сохраняется и открывается.

- [ ] **Шаг 6: коммит**

`git commit -m "feat: редактор с 3D-превью и сохранением проекта"`.

---

### Задача 12: расстановка орнаментов

**Файлы:**
- Создать: `Sources/BubwordsApp/Editor/TopPlacementView.swift`, `Sources/BubwordsApp/Editor/OrnamentBrowser.swift`
- Изменить: `EditorModel.swift`, `EditorView.swift`, `LettersPanel.swift`, `InspectorPanel.swift`
- Тесты: `Tests/BubwordsCoreTests/PlacementTests.swift`

**Интерфейсы:**
- Потребляет: `EditorModel`, `OrnamentLibrary`, `OrnamentShape.transformed` (Задача 3), `Project`.
- Выдаёт:
  - `TopPlacementView` — `Canvas` с контурами букв (заполнение `evenOdd`) и следами орнаментов; жесты: перетаскивание (смещение `center`), масштабирование щипком (`sizeMM`), поворот (`rotationDegrees`), выбор буквы касанием.
  - `OrnamentBrowser` — сетка миниатюр, фильтр по категориям, кнопка «Импорт…» (SVG, PNG).
  - Функции модели: `EditorModel.setOrnament(letterIndex:id:)`, `removeOrnament(letterIndex:)`, `moveOrnament(letterIndex:by:)`, `resizeOrnament(letterIndex:to:)`, `rotateOrnament(letterIndex:by:)`.
  - `public func defaultPlacement(for outline: GlyphOutline, ornament: OrnamentShape) -> OrnamentPlacement` — орнамент по центру буквы, размер 60% от высоты буквы (чистый слой, тестируется).

- [ ] **Шаг 1: написать падающие тесты**

- `testDefaultPlacementCentersOrnament`: `center` равен центру габаритов буквы ± 0,01; `sizeMM` равен 0,6 × высота буквы.
- `testDefaultPlacementFitsNarrowLetter`: для узкой буквы «I» размер ограничен шириной буквы (не больше 90% ширины).
- `testMoveAccumulates`: два смещения на 3 мм по X дают `center.x` +6.
- `testResizeClampsToRange`: размер ограничен диапазоном 5…200% высоты буквы.
- `testRemoveOrnament`: после удаления `ornaments[index] == nil` и `ornamentIDs[index] == nil`.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test --filter PlacementTests`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать вид сверху и браузер**

Миниатюры — из `OrnamentShape` (контуры в `Path`), без растеризации. Выбранная буква подсвечивается. Импорт файла: `NSOpenPanel` с типами SVG и PNG; путь сохраняется в `ornamentIDs`.

- [ ] **Шаг 4: прогнать тесты и проверить руками**

`swift test`. В приложении: выбрать букву, назначить орнамент из библиотеки, перетащить, повернуть, увеличить; импортировать свой SVG; убедиться, что превью и предупреждения обновляются.

- [ ] **Шаг 5: коммит**

`git commit -m "feat: расстановка орнаментов и браузер библиотеки"`.

---

### Задача 13: отзывчивость сборки

**Файлы:**
- Создать: `Sources/BubwordsGeometry/BuildCache.swift`, `Sources/BubwordsCore/Model/BuildQuality.swift`
- Изменить: `Sources/BubwordsGeometry/WordBuilder.swift`, `Sources/BubwordsApp/Editor/EditorModel.swift`
- Тесты: `Tests/BubwordsGeometryTests/BuildCacheTests.swift`

**Интерфейсы:**
- Потребляет: `buildWord` (Задача 6), `EditorModel` (Задача 11).
- Выдаёт:
  - `public enum BuildQuality: Sendable, Equatable { case preview, export; public var traceOptions: TraceOptions; public var refineToleranceMM: Double }` — `preview`: шаг пикселя 0,2 мм, допуск 0,1 мм; `export`: 0,1 мм и 0,03 мм.
  - `public actor BuildCache { public func body(key: String, build: () throws -> TriangleMesh) throws -> TriangleMesh }` — ключ — хеш параметров буквы и её орнамента; `buildWord` принимает `quality` и `cache`.
  - `buildWord(_:ornamentResolver:quality:cache:) throws -> WordBuild`
  - `EditorModel.rebuild()`: задержка 150 мс после последнего изменения, отмена предыдущей сборки, качество `preview` для экрана и `export` для файла.

- [ ] **Шаг 1: написать падающие тесты**

- `testCacheHitReturnsSameMesh`: два вызова с одним ключом → счётчик сборок равен 1, результаты совпадают по числу треугольников и объёму.
- `testDifferentKeysBuildSeparately`: разные ключи → счётчик 2.
- `testChangingOneLetterRebuildsOnlyIt`: слово из 5 букв, изменение орнамента на одной → пересобрана одна буква (счётчик сборок тел увеличился на 1).
- `testPreviewIsLighterThanExport`: у `preview` меньше треугольников и меньше время сборки, чем у `export`, на одном и том же слове; оба замкнуты.
- `testCancellationStopsBuild`: отменённая задача не публикует результат (проверка на `EditorModel` через флаг).
- `testExportUsesExportQuality`: экспорт файла даёт тело, совпадающее с `buildWord(quality: .export)`.

- [ ] **Шаг 2: убедиться, что тесты падают**

`swift test --filter BuildCacheTests`. Ожидается ошибка компиляции.

- [ ] **Шаг 3: реализовать кэш, качество и отмену**

Ключ буквы: символ, шрифт, параметры формы, идентификатор и положение орнамента, параметры рельефа, качество. В `EditorModel` — `Task` с `Task.sleep` 150 мс и `Task.checkCancellation()` перед публикацией.

- [ ] **Шаг 4: прогнать тесты и проверить руками**

`swift test`. В приложении: слово из 8 букв с орнаментами; ползунок толщины не должен вызывать зависаний, изменение одного орнамента пересобирает одну букву.

- [ ] **Шаг 5: коммит**

`git commit -m "feat: кэш сборки по буквам, уровни качества, отмена"`.

---

### Задача 14: сборка приложения и документация

**Файлы:**
- Создать: `Scripts/make-app.sh`, `README.md`
- Изменить: `Package.swift` (ресурсы приложения)

**Интерфейсы:**
- Потребляет: всё вышеперечисленное.
- Выдаёт: `build/Bubwords.app`, который открывается двойным щелчком.

- [ ] **Шаг 1: написать скрипт сборки**

`Scripts/make-app.sh`: `swift build -c release`, затем сборка `Bubwords.app` с `Contents/MacOS/Bubwords`, `Contents/Info.plist` (идентификатор `ru.bubwords.app`, `NSHighResolutionCapable`, типы документов `.bubwords`, STL, 3MF) и копирование бандла ресурсов в `Contents/Resources`.

- [ ] **Шаг 2: проверить запуск**

`./Scripts/make-app.sh && open build/Bubwords.app`. Приложение запускается, создаёт слово, экспортирует STL и 3MF, открывает файл в Bambu Studio.

- [ ] **Шаг 3: написать README на русском**

Разделы: что делает приложение, запуск и сборка, как пользоваться, ограничения (один цвет, стол 256 мм, тонкие детали), лицензии орнаментов (Twemoji, CC-BY 4.0) и зависимостей (Manifold — Apache-2.0).

- [ ] **Шаг 4: финальная проверка на обычном пути**

Собрать слово из 5–6 букв с разными орнаментами, экспортировать 3MF, нарезать в Bambu Studio и напечатать на P1S. Зафиксировать в README рекомендуемые параметры печати (слой 0,16–0,20 мм, сопло 0,4 мм, без поддержек), если они подтвердятся.

- [ ] **Шаг 5: коммит**

`git commit -m "feat: сборка Bubwords.app и документация"`.

---

## Порядок и зависимости

- Задача 1 — точка решения: без неё Задачи 4 и 5 не начинаются.
- Задачи 2 → 3 → 4 → 5 → 6 идут строго последовательно (каждая опирается на интерфейсы предыдущей).
- Задачи 7, 8, 9, 10 зависят от 2–6 и могут выполняться в любом порядке после них.
- Задачи 11 → 12 → 13 — приложение; 14 — завершение.
- После Задачи 4 и после Задачи 6 стоит напечатать по одной пробной букве: раньше узнать о проблемах с формой и рельефом, чем строить интерфейс.

## Что осталось решить пользователю

- Набор орнаментов: Twemoji (CC-BY 4.0, требует указания авторства) скачивается и подходит. Noto Emoji (Apache-2.0) я скачать не смог; если он предпочтительнее, путь к файлам нужно уточнить.
- Шрифты: в приложении будет системный Arial Rounded Bold и загрузка своих файлов. Если планируются конкретные шрифты, их лицензии стоит проверить заранее.
