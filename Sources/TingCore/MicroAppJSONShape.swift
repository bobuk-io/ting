import Foundation

/// The `entries` and `map` options of a `json` step: they turn the value at its path into a list,
/// such as the options of a `choose` step. `entries` goes first, then `map`.
public struct MicroAppJSONShape: Equatable, Sendable {
    public struct Field: Equatable, Sendable {
        public var name: String
        public var path: MicroAppJSONPath

        public init(name: String, path: MicroAppJSONPath) {
            self.name = name
            self.path = path
        }
    }

    public enum Map: Equatable, Sendable {
        /// Each item becomes the value at the path.
        case value(MicroAppJSONPath)
        /// Each item becomes an object with these keys, in file order.
        case object([Field])
    }

    /// An object becomes a list of `{"key": …, "value": …}`, sorted by key: the JSON parser does
    /// not keep the order of the text, and a plain `json` step sorts keys too.
    public var entries: Bool
    public var map: Map?

    public init(entries: Bool = false, map: Map? = nil) {
        self.entries = entries
        self.map = map
    }

    public struct ShapeError: Error, Equatable, Sendable, CustomStringConvertible {
        public var description: String
    }

    /// The value at `path` of the JSON in `data`, reshaped, as compact JSON of at most `limit` bytes.
    ///
    /// A map can repeat a large value once per item and key, so a small input could ask for
    /// gigabytes. The list is therefore never built: items are written one by one, and the first
    /// byte over the limit ends the step.
    public func apply(to data: Data, at path: MicroAppJSONPath, limit: Int) throws -> String {
        let root = try path.value(in: MicroAppJSONPath.document(data))
        var writer = Writer(limit: limit)
        try writer.append("[")
        if entries {
            guard let object = root as? [String: Any] else {
                throw ShapeError(description: "`entries` needs a JSON object at `\(path)`")
            }
            for (index, key) in object.keys.sorted().enumerated() {
                try write(["key": key, "value": object[key] ?? NSNull()] as [String: Any], index: index, to: &writer)
            }
        } else {
            guard let list = root as? [Any] else {
                throw ShapeError(description: "`map` needs a JSON list at `\(path)`; use `entries: true` for an object")
            }
            for (index, item) in list.enumerated() { try write(item, index: index, to: &writer) }
        }
        try writer.append("]")
        return writer.text
    }

    private func write(_ item: Any, index: Int, to writer: inout Writer) throws {
        if index > 0 { try writer.append(",") }
        func pick(_ path: MicroAppJSONPath) throws -> Any {
            do { return try path.value(in: item) } catch MicroAppJSONPath.PickError.missing(let missing) {
                throw ShapeError(description: "item \(index) has no `\(missing)`")
            }
        }
        switch map {
        case nil:
            try writer.write(item)
        case .value(let path):
            try writer.write(try pick(path))
        case .object(let fields):
            try writer.append("{")
            for (position, field) in fields.enumerated() {
                if position > 0 { try writer.append(",") }
                try writer.quote(field.name)
                try writer.append(":")
                try writer.write(try pick(field.path))
            }
            try writer.append("}")
        }
    }

    /// Writes compact JSON and stops at the limit.
    private struct Writer {
        let limit: Int
        var text = ""

        mutating func append(_ piece: String) throws {
            guard piece.utf8.count <= limit - text.utf8.count else {
                throw ShapeError(description: "the result is larger than \(limit) bytes")
            }
            text += piece
        }

        mutating func quote(_ value: String) throws {
            // Escaping only makes a string longer: a hopeless one is refused before the copy.
            guard value.utf8.count <= limit - text.utf8.count else { return try append(value) }
            try append(MicroAppJSON.quote(value))
        }

        mutating func write(_ value: Any) throws {
            switch value {
            case let string as String:
                try quote(string)
            case is NSNull:
                try append("null")
            case let number as NSNumber:
                // Numbers and booleans read the same as in a plain `json` step.
                try append(MicroAppJSONPath.text(of: number))
            case let list as [Any]:
                try append("[")
                for (index, item) in list.enumerated() {
                    if index > 0 { try append(",") }
                    try write(item)
                }
                try append("]")
            case let object as [String: Any]:
                try append("{")
                for (index, key) in object.keys.sorted().enumerated() {
                    if index > 0 { try append(",") }
                    try quote(key)
                    try append(":")
                    try write(object[key] ?? NSNull())
                }
                try append("}")
            default:
                // JSONSerialization gives only the types above.
                throw ShapeError(description: "the JSON has a value Ting cannot write")
            }
        }
    }
}
