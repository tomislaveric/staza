import Foundation

/// A minimal reader for Mapbox Vector Tiles (protobuf), only as far as the light ride needs it:
/// layers, feature tags and geometry in tile units.
struct VectorTile {
    struct Point: Equatable {
        var x: Int32
        var y: Int32
    }

    enum GeometryType: Int {
        case unknown = 0, point, line, polygon
    }

    struct Feature {
        var type: GeometryType
        var tags: [String: Double]
        var strings: [String: String]
        /// Lines, or closed rings without the repeated last point.
        var parts: [[Point]]
    }

    struct Layer {
        var name: String
        var extent: Double
        var features: [Feature]
    }

    enum DecodingError: Error { case malformed }

    let layers: [Layer]

    /// Decodes only the named layers; the others are skipped unread.
    init(data: Data, layers wanted: Set<String>) throws {
        var reader = ProtobufReader(bytes: [UInt8](data))
        var layers: [Layer] = []
        while let field = try reader.nextField() {
            guard field.number == 3, case .bytes(let range) = field.value else { continue }
            if let layer = try Self.layer(reader.sub(range), wanted: wanted) { layers.append(layer) }
        }
        self.layers = layers
    }

    func layer(_ name: String) -> Layer? { layers.first { $0.name == name } }

    private enum Value { case number(Double), string(String) }

    private static func layer(_ source: ProtobufReader, wanted: Set<String>) throws -> Layer? {
        var reader = source
        var name = "", extent = 4096.0
        var keys: [String] = [], values: [Value] = [], features: [Range<Int>] = []
        while let field = try reader.nextField() {
            switch (field.number, field.value) {
            case (1, .bytes(let range)): name = reader.string(range)
            case (2, .bytes(let range)): features.append(range)
            case (3, .bytes(let range)): keys.append(reader.string(range))
            case (4, .bytes(let range)): values.append(try value(reader.sub(range)))
            case (5, .varint(let raw)): extent = Double(raw)
            default: break
            }
        }
        guard wanted.contains(name), extent > 0 else { return nil }
        return Layer(name: name, extent: extent, features: try features.map { try feature(reader.sub($0), keys: keys, values: values) })
    }

    private static func value(_ source: ProtobufReader) throws -> Value {
        var reader = source
        var result = Value.number(0)
        while let field = try reader.nextField() {
            switch (field.number, field.value) {
            case (1, .bytes(let range)): result = .string(reader.string(range))
            case (2, .fixed32(let raw)): result = .number(Double(Float(bitPattern: raw)))
            case (3, .fixed64(let raw)): result = .number(Double(bitPattern: raw))
            case (4, .varint(let raw)): result = .number(Double(Int64(bitPattern: raw)))
            case (5, .varint(let raw)), (7, .varint(let raw)): result = .number(Double(raw))
            case (6, .varint(let raw)): result = .number(Double(Int64(raw >> 1) ^ -Int64(raw & 1)))
            default: break
            }
        }
        return result
    }

    private static func feature(_ source: ProtobufReader, keys: [String], values: [Value]) throws -> Feature {
        var reader = source
        var tags: [UInt64] = [], commands: [UInt64] = []
        var type = GeometryType.unknown
        while let field = try reader.nextField() {
            switch (field.number, field.value) {
            case (2, .bytes(let range)): tags = try reader.packedVarints(range)
            case (3, .varint(let raw)): type = GeometryType(rawValue: Int(truncatingIfNeeded: raw)) ?? .unknown
            case (4, .bytes(let range)): commands = try reader.packedVarints(range)
            default: break
            }
        }
        var numbers: [String: Double] = [:], strings: [String: String] = [:]
        for pair in stride(from: 0, to: tags.count - 1, by: 2) {
            guard let key = Int(exactly: tags[pair]), let index = Int(exactly: tags[pair + 1]),
                  keys.indices.contains(key), values.indices.contains(index) else { throw DecodingError.malformed }
            switch values[index] {
            case .number(let number): numbers[keys[key]] = number
            case .string(let string): strings[keys[key]] = string
            }
        }
        return Feature(type: type, tags: numbers, strings: strings, parts: try geometry(commands))
    }

    private static func geometry(_ commands: [UInt64]) throws -> [[Point]] {
        var parts: [[Point]] = [], current: [Point] = []
        var x: Int32 = 0, y: Int32 = 0, index = 0
        func delta(_ raw: UInt64) -> Int32 {
            let value = UInt32(truncatingIfNeeded: raw)
            return Int32(bitPattern: value >> 1) ^ -Int32(bitPattern: value & 1)
        }
        while index < commands.count {
            let id = commands[index] & 7, count = Int(truncatingIfNeeded: (commands[index] >> 3) & 0x1FFF_FFFF)
            index += 1
            switch id {
            case 1, 2:
                guard count <= (commands.count - index) / 2 else { throw DecodingError.malformed }
                for _ in 0..<count {
                    x = x &+ delta(commands[index])
                    y = y &+ delta(commands[index + 1])
                    index += 2
                    if id == 1 {
                        if !current.isEmpty { parts.append(current) }
                        current = []
                    }
                    current.append(Point(x: x, y: y))
                }
            case 7:
                if current.count > 1, current.first == current.last { current.removeLast() }
            default: throw DecodingError.malformed
            }
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }
}

/// Reads protobuf fields from a byte range. Every read is bounds checked: tiles come from the network.
struct ProtobufReader {
    enum Value { case varint(UInt64), fixed64(UInt64), bytes(Range<Int>), fixed32(UInt32) }

    private let bytes: [UInt8]
    private var position: Int
    private let end: Int

    init(bytes: [UInt8]) {
        self.bytes = bytes
        position = 0
        end = bytes.count
    }

    private init(bytes: [UInt8], range: Range<Int>) {
        self.bytes = bytes
        position = range.lowerBound
        end = range.upperBound
    }

    func sub(_ range: Range<Int>) -> ProtobufReader { ProtobufReader(bytes: bytes, range: range) }
    func string(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }

    func packedVarints(_ range: Range<Int>) throws -> [UInt64] {
        var reader = sub(range), values: [UInt64] = []
        values.reserveCapacity(range.count)
        while reader.position < reader.end { values.append(try reader.varint()) }
        return values
    }

    mutating func nextField() throws -> (number: Int, value: Value)? {
        guard position < end else { return nil }
        let key = try varint()
        let number = Int(truncatingIfNeeded: key >> 3)
        switch key & 7 {
        case 0: return (number, .varint(try varint()))
        case 1: return (number, .fixed64(try fixed(8)))
        case 2:
            guard let length = Int(exactly: try varint()), length <= end - position else { throw VectorTile.DecodingError.malformed }
            defer { position += length }
            return (number, .bytes(position..<(position + length)))
        case 5: return (number, .fixed32(UInt32(truncatingIfNeeded: try fixed(4))))
        default: throw VectorTile.DecodingError.malformed
        }
    }

    private mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0, shift: UInt64 = 0
        while position < end, shift < 64 {
            let byte = bytes[position]
            position += 1
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
        }
        throw VectorTile.DecodingError.malformed
    }

    private mutating func fixed(_ count: Int) throws -> UInt64 {
        guard count <= end - position else { throw VectorTile.DecodingError.malformed }
        var result: UInt64 = 0
        for index in 0..<count { result |= UInt64(bytes[position + index]) << UInt64(8 * index) }
        position += count
        return result
    }
}
