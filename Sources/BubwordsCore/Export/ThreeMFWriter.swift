import Foundation

#if canImport(FoundationXML)
import FoundationXML
#endif

/// Ошибки экспорта и чтения 3MF.
public enum ThreeMFError: Error, LocalizedError {
    /// Тело не замкнуто (Manifold-статус «не ок»).
    case notClosedSolid
    /// В сетке есть нечисловые координаты.
    case nonFiniteVertices
    /// Пустая сетка.
    case emptyMesh
    /// Не удалось прочитать ZIP-архив.
    case brokenArchive(String)
    /// В архиве нет обязательной записи 3MF.
    case missingEntry(String)
    /// Модель в архиве не разобрана.
    case brokenModel(String)
    /// Архив собран неверно.
    case invalidArchive(String)

    public var errorDescription: String? {
        switch self {
        case .notClosedSolid:
            return "Экспорт запрещён: тело не замкнуто."
        case .nonFiniteVertices:
            return "Эккспорт запрещён: в сетке есть NaN или бесконечности."
        case .emptyMesh:
            return "Экспорт запрещён: сетка пуста."
        case .brokenArchive(let detail):
            return "Файл 3MF повреждён: \(detail)"
        case .missingEntry(let name):
            return "В архиве 3MF нет обязательной записи «\(name)»."
        case .brokenModel(let detail):
            return "Модель 3MF не разобрана: \(detail)"
        case .invalidArchive(let detail):
            return "Некорректный архив 3MF: \(detail)"
        }
    }
}

// MARK: - Запись 3MF

/// Записывает 3MF-файл: ZIP без сжатия (stored) с собственным CRC32.
///
/// Координаты записываются как есть: 3MF — Z вверх, миллиметры,
/// начало координат в центре стола. Позиционирование модели на платформе делает вызывающий код.
public func writeThreeMF(_ mesh: TriangleMesh, to url: URL, objectName: String) throws {
    try writeThreeMF([mesh], objectNames: [objectName], to: url)
}

/// Записывает 3MF-файл с несколькими объектами (по одному на тело).
public func writeThreeMF(_ meshes: [TriangleMesh], objectNames: [String], to url: URL) throws {
    guard !meshes.isEmpty else { throw ThreeMFError.emptyMesh }
    guard meshes.count == objectNames.count else {
        throw ThreeMFError.invalidArchive("Число тел (\(meshes.count)) не совпадает с числом имён (\(objectNames.count)).")
    }

    for mesh in meshes {
        guard !mesh.vertices.isEmpty else { throw ThreeMFError.emptyMesh }
        for vertex in mesh.vertices {
            guard vertex.x.isFinite, vertex.y.isFinite, vertex.z.isFinite else {
                throw ThreeMFError.nonFiniteVertices
            }
        }
        // Экспортировать можно только замкнутое тело (Manifold-статус «ок»).
        guard solidStats(mesh).isClosed else {
            throw ThreeMFError.notClosedSolid
        }
    }

    let modelXML = makeModelXML(meshes: meshes, objectNames: objectNames)

    let archive = ZipArchive(entries: [
        ZipEntry(name: "[Content_Types].xml", data: Data(ThreeMFModel.contentTypesXML.utf8)),
        ZipEntry(name: "_rels/.rels", data: Data(ThreeMFModel.relationshipsXML.utf8)),
        ZipEntry(name: "3D/3dmodel.model", data: Data(modelXML.utf8))
    ])

    let directory = url.deletingLastPathComponent()
    if !directory.path.isEmpty {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    try archive.write(to: url)
}

/// Читает 3MF-файл: разбор ZIP и XML модели.
///
/// Возвращает сетку; при нескольких объектах их вершины объединяются в одну сетку.
public func readThreeMF(_ url: URL) throws -> TriangleMesh {
    let archive = try ZipArchive(contentsOf: url)
    guard let modelData = archive.data(for: "3D/3dmodel.model") else {
        throw ThreeMFError.missingEntry("3D/3dmodel.model")
    }
    let text = String(decoding: modelData, as: UTF8.self)
    return try parseModelXML(text)
}

// MARK: - XML модели

private enum ThreeMFModel {
    static let contentTypesXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
      <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
      <Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/>
    </Types>
    """

    static let relationshipsXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
      <Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>
    </Relationships>
    """
}

/// Собирает XML 3MF-модели: один ресурс на каждое тело.
private func makeModelXML(meshes: [TriangleMesh], objectNames: [String]) -> String {
    var xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02">
      <metadata name="Application">Bubwords</metadata>
      <resources>

    """

    for (index, mesh) in meshes.enumerated() {
        let objectID = index + 1
        let name = xmlEscape(objectNames[index])
        xml += "    <object id=\"\(objectID)\" type=\"model\" name=\"\(name)\">\n"
        xml += "      <mesh>\n"
        xml += "        <vertices>\n"
        for vertex in mesh.vertices {
            xml += "          <vertex x=\"\(format(vertex.x))\" y=\"\(format(vertex.y))\" z=\"\(format(vertex.z))\"/>\n"
        }
        xml += "        </vertices>\n"
        xml += "        <triangles>\n"
        var index = 0
        while index + 2 < mesh.indices.count {
            xml += "          <triangle v1=\"\(mesh.indices[index])\" v2=\"\(mesh.indices[index + 1])\" v3=\"\(mesh.indices[index + 2])\"/>\n"
            index += 3
        }
        xml += "        </triangles>\n"
        xml += "      </mesh>\n"
        xml += "    </object>\n"
    }

    xml += "  </resources>\n"
    xml += "  <build>\n"
    for index in meshes.indices {
        xml += "    <item objectid=\"\(index + 1)\"/>\n"
    }
    xml += "  </build>\n"
    xml += "</model>\n"
    return xml
}

/// Число в XML: до шести знаков после запятой, без локали.
private func format(_ value: Double) -> String {
    String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
}

/// Экранирование текста XML.
private func xmlEscape(_ text: String) -> String {
    var result = ""
    result.reserveCapacity(text.count)
    for character in text {
        switch character {
        case "&": result += "&amp;"
        case "<": result += "&lt;"
        case ">": result += "&gt;"
        case "\"": result += "&quot;"
        case "'": result += "&apos;"
        default: result.append(character)
        }
    }
    return result
}

// MARK: - Разбор XML модели

/// Сборщик вершин и треугольников из 3D/3dmodel.model.
private final class ModelXMLParser: NSObject, XMLParserDelegate {
    var vertices: [Vec3] = []
    var indices: [UInt32] = []
    var failure: String?

    /// Смещение индексов вершин текущего объекта (у каждого объекта своя нумерация).
    private var vertexBase: UInt32 = 0

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch elementName {
        case "mesh":
            // Новый объект — индексы вершин считаются заново.
            vertexBase = UInt32(vertices.count)
        case "vertex":
            guard let x = attributeDict["x"].flatMap(Double.init),
                  let y = attributeDict["y"].flatMap(Double.init),
                  let z = attributeDict["z"].flatMap(Double.init) else {
                failure = "некорректная вершина"
                return
            }
            vertices.append(Vec3(x: x, y: y, z: z))
        case "triangle":
            guard let v1 = attributeDict["v1"].flatMap(UInt32.init),
                  let v2 = attributeDict["v2"].flatMap(UInt32.init),
                  let v3 = attributeDict["v3"].flatMap(UInt32.init) else {
                failure = "некорректный треугольник"
                return
            }
            indices.append(contentsOf: [vertexBase + v1, vertexBase + v2, vertexBase + v3])
        default:
            break
        }
    }
}

/// Разбирает XML 3MF-модели в сетку.
private func parseModelXML(_ text: String) throws -> TriangleMesh {
    let delegate = ModelXMLParser()
    let parser = XMLParser(data: Data(text.utf8))
    parser.delegate = delegate
    parser.shouldProcessNamespaces = false

    guard parser.parse() else {
        throw ThreeMFError.brokenModel(parser.parserError?.localizedDescription ?? "ошибка разбора XML")
    }
    if let failure = delegate.failure {
        throw ThreeMFError.brokenModel(failure)
    }
    guard !delegate.vertices.isEmpty, !delegate.indices.isEmpty else {
        throw ThreeMFError.brokenModel("в модели нет вершин или треугольников")
    }
    return TriangleMesh(vertices: delegate.vertices, indices: delegate.indices)
}

// MARK: - ZIP (без сжатия, собственный CRC32)

/// Запись ZIP-архива без сжатия (stored).
struct ZipEntry {
    let name: String
    let data: Data
}

/// Прочитанная запись ZIP-архива.
struct ZipEntryInfo {
    let name: String
    let crc32: UInt32
    let size: Int
}

/// Минимальный ZIP-ридер/райдер: central directory, записи без сжатия.
struct ZipArchive {
    let entries: [ZipEntryInfo]
    private let payload: [String: Data]

    init(entries: [ZipEntry]) {
        var infos: [ZipEntryInfo] = []
        var payload: [String: Data] = [:]
        for entry in entries {
            infos.append(ZipEntryInfo(name: entry.name, crc32: Crc32.checksum(entry.data), size: entry.data.count))
            payload[entry.name] = entry.data
        }
        self.entries = infos
        self.payload = payload
    }

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        self = try ZipArchive.read(data: data)
    }

    /// Данные записи по имени.
    func data(for name: String) -> Data? {
        payload[name]
    }

    /// Собирает ZIP-файл: локальные заголовки, central directory, EOCD.
    func write(to url: URL) throws {
        var output = Data()
        var directory = Data()
        var offsets: [Int] = []

        for entry in entries {
            guard let payload = payload[entry.name] else { continue }
            offsets.append(output.count)
            let nameBytes = Data(entry.name.utf8)
            let crc = Crc32.checksum(payload)
            let size = UInt32(payload.count)

            output.appendLittleEndian(UInt32(0x04034B50))   // сигнатура локального заголовка
            output.appendLittleEndian(UInt16(20))            // версия
            output.appendLittleEndian(UInt16(0))             // флаги
            output.appendLittleEndian(UInt16(0))             // метод: stored
            output.appendLittleEndian(UInt16(0))             // время
            output.appendLittleEndian(UInt16(0))             // дата
            output.appendLittleEndian(crc)
            output.appendLittleEndian(size)                 // сжатый размер
            output.appendLittleEndian(size)                 // исходный размер
            output.appendLittleEndian(UInt16(nameBytes.count))
            output.appendLittleEndian(UInt16(0))             // extra
            output.append(nameBytes)
            output.append(payload)
        }

        for (index, entry) in entries.enumerated() {
            guard let payload = payload[entry.name] else { continue }
            let nameBytes = Data(entry.name.utf8)
            let crc = Crc32.checksum(payload)
            let size = UInt32(payload.count)

            directory.appendLittleEndian(UInt32(0x02014B50)) // сигнатура записи каталога
            directory.appendLittleEndian(UInt16(20))         // версия создателя
            directory.appendLittleEndian(UInt16(20))         // версия
            directory.appendLittleEndian(UInt16(0))          // флаги
            directory.appendLittleEndian(UInt16(0))          // метод: stored
            directory.appendLittleEndian(UInt16(0))          // время
            directory.appendLittleEndian(UInt16(0))          // дата
            directory.appendLittleEndian(crc)
            directory.appendLittleEndian(size)
            directory.appendLittleEndian(size)
            directory.appendLittleEndian(UInt16(nameBytes.count))
            directory.appendLittleEndian(UInt16(0))          // extra
            directory.appendLittleEndian(UInt16(0))          // комментарий
            directory.appendLittleEndian(UInt16(0))          // номер диска
            directory.appendLittleEndian(UInt16(0))          // внутренние атрибуты
            directory.appendLittleEndian(UInt32(0))          // внешние атрибуты
            directory.appendLittleEndian(UInt32(offsets[index]))
            directory.append(nameBytes)
        }

        output.append(directory)
        // Смещение central directory — до того, как в файл добавлен сам EOCD.
        let directoryOffset = output.count - directory.count
        output.appendLittleEndian(UInt32(0x06054B50))        // EOCD
        output.appendLittleEndian(UInt16(0))                // диск
        output.appendLittleEndian(UInt16(0))                // диск каталога
        output.appendLittleEndian(UInt16(entries.count))    // записей на диске
        output.appendLittleEndian(UInt16(entries.count))    // всего записей
        output.appendLittleEndian(UInt32(directory.count))
        output.appendLittleEndian(UInt32(directoryOffset))
        output.appendLittleEndian(UInt16(0))                // комментарий

        try output.write(to: url, options: .atomic)
    }

    /// Разбирает ZIP-архив: ищет EOCD, читает central directory, достаёт данные записей.
    static func read(data: Data) throws -> ZipArchive {
        guard data.count >= 22 else {
            throw ThreeMFError.brokenArchive("файл слишком короткий")
        }

        // Конец central directory (EOCD) ищется с конца файла.
        var eocdOffset: Int?
        let lowerBound = max(0, data.count - 22 - 0xFFFF)
        var offset = data.count - 22
        while offset >= lowerBound {
            if data.readUInt32LE(at: offset) == 0x06054B50 {
                eocdOffset = offset
                break
            }
            offset -= 1
        }
        guard let eocd = eocdOffset else {
            throw ThreeMFError.brokenArchive("не найден конец каталога")
        }

        let entryCount = Int(data.readUInt16LE(at: eocd + 10))
        let directorySize = Int(data.readUInt32LE(at: eocd + 12))
        let directoryOffset = Int(data.readUInt32LE(at: eocd + 16))

        guard directoryOffset >= 0, directorySize >= 0,
              directoryOffset + directorySize <= data.count else {
            throw ThreeMFError.brokenArchive("каталог выходит за пределы файла")
        }

        var infos: [ZipEntryInfo] = []
        var payload: [String: Data] = [:]

        var cursor = directoryOffset
        for _ in 0..<entryCount {
            guard cursor + 46 <= data.count, data.readUInt32LE(at: cursor) == 0x02014B50 else {
                throw ThreeMFError.brokenArchive("повреждена запись каталога")
            }
            let method = data.readUInt16LE(at: cursor + 10)
            let crc = data.readUInt32LE(at: cursor + 16)
            let compressedSize = Int(data.readUInt32LE(at: cursor + 20))
            let uncompressedSize = Int(data.readUInt32LE(at: cursor + 24))
            let nameLength = Int(data.readUInt16LE(at: cursor + 28))
            let extraLength = Int(data.readUInt16LE(at: cursor + 30))
            let commentLength = Int(data.readUInt16LE(at: cursor + 32))
            let localOffset = Int(data.readUInt32LE(at: cursor + 42))

            guard cursor + 46 + nameLength <= data.count else {
                throw ThreeMFError.brokenArchive("обрыв записи каталога")
            }
            let nameData = data.subdata(in: (cursor + 46)..<(cursor + 46 + nameLength))
            let name = String(decoding: nameData, as: UTF8.self)

            guard method == 0 else {
                throw ThreeMFError.brokenArchive("запись «\(name)» сжата, поддерживается только формат без сжатия")
            }

            guard localOffset + 30 <= data.count, data.readUInt32LE(at: localOffset) == 0x04034B50 else {
                throw ThreeMFError.brokenArchive("повреждён локальный заголовок «\(name)»")
            }
            let localNameLength = Int(data.readUInt16LE(at: localOffset + 26))
            let localExtraLength = Int(data.readUInt16LE(at: localOffset + 28))
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard dataStart + compressedSize <= data.count else {
                throw ThreeMFError.brokenArchive("данные «\(name)» выходят за пределы файла")
            }
            let bytes = data.subdata(in: dataStart..<(dataStart + compressedSize))
            guard Crc32.checksum(bytes) == crc else {
                throw ThreeMFError.brokenArchive("несовпадение CRC32 в «\(name)»")
            }
            guard compressedSize == uncompressedSize else {
                throw ThreeMFError.brokenArchive("несовпадение размера в «\(name)»")
            }

            infos.append(ZipEntryInfo(name: name, crc32: crc, size: uncompressedSize))
            payload[name] = bytes

            cursor += 46 + nameLength + extraLength + commentLength
        }

        return ZipArchive(entries: infos, payload: payload)
    }

    private init(entries: [ZipEntryInfo], payload: [String: Data]) {
        self.entries = entries
        self.payload = payload
    }
}

// MARK: - CRC32

/// Контрольная сумма CRC32 (IEEE 802.3), собственная реализация.
enum Crc32 {
    private static let table: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for index in 0..<256 {
            var value = UInt32(index)
            for _ in 0..<8 {
                value = (value & 1) == 1 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1)
            }
            table[index] = value
        }
        return table
    }()

    /// Считает CRC32 для массива байт.
    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = table[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

// MARK: - Вспомогательное чтение little-endian

private extension Data {
    func readUInt16LE(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }

    mutating func appendLittleEndian(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendLittleEndian(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
