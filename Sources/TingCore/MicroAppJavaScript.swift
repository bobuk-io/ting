import Foundation

// A micro-app written as one JavaScript file. Its metadata is YAML inside the first comment:
//
//     /*---
//     format: ting.app/1
//     name: Translate Clipboard
//     description: Pick a translation of the clipboard.
//     permissions: [clipboard.read, clipboard.write, lingva:translate]
//     ---*/
//     async function run(ting) { … }
//
// Everything here reads the text only. Nothing in this file runs JavaScript, so Ting can list a file
// that nobody has approved. The format is described in `docs/micro-apps/JAVASCRIPT.md`.

/// Something of the Mac or of Ting that a script reaches only when its file lists it.
public enum MicroAppPermission: String, CaseIterable, Sendable {
    // The names of the built-in calls, so `ting.call` needs no second list.
    case lingvaTranslate = "lingva:translate"
    case lingvaLanguages = "lingva:languages"
    case clipboardRead = "clipboard.read"
    case clipboardWrite = "clipboard.write"
    case notify

    /// For the approval panel.
    public var summary: String {
        switch self {
        case .lingvaTranslate: "translate text with Lingva"
        case .lingvaLanguages: "list Lingva's languages"
        case .clipboardRead: "read the clipboard"
        case .clipboardWrite: "replace the clipboard"
        case .notify: "show notifications"
        }
    }
}

/// What a `.js` micro-app has instead of steps. Its code is `MicroApp.source`: the text that was
/// checked and hashed is also the text that runs.
public struct MicroAppJavaScript: Equatable, Sendable {
    public static let format = "ting.app/1"
    public static let fileExtension = "js"
    public static let keys = ["format", "name", "icon", "description", "permissions", "timeout"]
    public static let requiredKeys = ["format", "name", "description", "permissions"]
    static let opening = "/*---"
    static let closing = "---*/"

    /// In file order, each once.
    public var permissions: [MicroAppPermission]

    public init(permissions: [MicroAppPermission]) {
        self.permissions = permissions
    }

    public static func isFile(_ name: String) -> Bool { name.hasSuffix("." + fileExtension) }

    // MARK: Checking

    /// Checks the metadata and that there is a `run` function, without running the file.
    static func check(_ text: String, file: String, maxTimeLimit: Int) -> Result<MicroApp, MicroAppFailure> {
        var check = Check(file: file, maxTimeLimit: max(1, maxTimeLimit))
        if let app = check.run(text), check.issues.isEmpty { return .success(app) }
        let sorted = check.issues.enumerated().sorted { ($0.element.line, $0.offset) < ($1.element.line, $1.offset) }.map(\.element)
        return .failure(MicroAppFailure(issues: sorted, name: check.name))
    }

    private struct Check {
        let file: String
        let maxTimeLimit: Int
        var issues: [MicroAppIssue] = []
        var name: String?

        init(file: String, maxTimeLimit: Int) {
            self.file = file
            self.maxTimeLimit = maxTimeLimit
        }

        mutating func fail(_ line: Int, _ message: String) {
            issues.append(MicroAppIssue(file: file, line: line, message: message))
        }

        /// The YAML between the markers. The comment must end where the metadata ends: with an earlier
        /// `*/`, JavaScript would run text that Ting reads as metadata.
        mutating func frontMatter(_ text: String) -> String? {
            // "\r\n" is one Character in Swift, so a file with such line ends would not split at "\n".
            let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            func trimmed(_ line: String) -> String {
                var line = Substring(line)
                while let last = line.last, last == " " || last == "\t" { line = line.dropLast() }
                return String(line)
            }
            guard trimmed(lines[0]) == MicroAppJavaScript.opening else {
                fail(1, "the file must start with a `\(MicroAppJavaScript.opening)` line and its metadata")
                return nil
            }
            // By Unicode scalars, as JavaScript reads it. A scalar such as U+0600 joins the `*` after it into
            // one Character, and a search by Characters would not see the end of the comment.
            guard let end = lines.indices.dropFirst().first(where: { lines[$0].unicodeScalars.contains("*/".unicodeScalars) }) else {
                fail(1, "the metadata has no closing `\(MicroAppJavaScript.closing)` line")
                return nil
            }
            guard trimmed(lines[end]) == MicroAppJavaScript.closing else {
                fail(end + 1, "`*/` ends the metadata comment here; close the metadata with a `\(MicroAppJavaScript.closing)` line and do not use `*/` inside it")
                return nil
            }
            return lines[1..<end].joined(separator: "\n")
        }

        mutating func run(_ text: String) -> MicroApp? {
            let stem = String(file.dropLast(MicroAppJavaScript.fileExtension.count + 1))
            if !MicroAppChecker.isKebabCase(stem) {
                fail(1, "the file name `\(stem)` must be kebab-case (a-z and 0-9 words joined by `-`), because it is the id")
            }
            guard let yaml = frontMatter(text) else { return nil }
            let root: YAMLNode
            do {
                // The empty line stands for the opening marker, so every line number is that of the file,
                // also one inside a message.
                root = try YAMLSubset.parse("\n" + yaml)
            } catch let error as YAMLError {
                fail(error.line, error.message)
                return nil
            } catch {
                fail(1, "\(error)")
                return nil
            }
            guard case .mapping(let entries, _) = root else {
                fail(root.line, "the metadata must be `key: value` lines")
                return nil
            }
            var top: [String: YAMLEntry] = [:]
            for entry in entries {
                if MicroAppJavaScript.keys.contains(entry.key) {
                    top[entry.key] = entry
                } else {
                    fail(entry.keyLine, "unknown key `\(entry.key)`; allowed: \(MicroAppJavaScript.keys.joined(separator: ", "))")
                }
            }
            for key in MicroAppJavaScript.requiredKeys where top[key] == nil {
                fail(1, "missing required key `\(key)`" + (key == "permissions" ? "; write `permissions: []` for none" : ""))
            }
            if let format = line(top["format"]), format != MicroAppJavaScript.format, let entry = top["format"] {
                fail(entry.value.line, "`format` must be `\(MicroAppJavaScript.format)`, not `\(format)`")
            }
            name = line(top["name"])
            let description = line(top["description"])
            var icon: MicroIcon?
            if let entry = top["icon"], let text = line(entry) {
                icon = MicroIcon(text)
                if icon == nil { fail(entry.value.line, "`icon` must be \(MicroIcon.rule)") }
            }
            var timeLimit = MicroAppRunRules.timeLimit
            if let entry = top["timeout"] {
                if case .scalar(let s) = entry.value, s.style == .plain, let seconds = Int(s.value), (1...maxTimeLimit).contains(seconds) {
                    timeLimit = TimeInterval(seconds)
                } else {
                    fail(entry.value.line, "`timeout` must be a whole number of seconds from 1 to \(maxTimeLimit)")
                }
            }
            let permissions = top["permissions"].map { self.permissions($0) } ?? []
            // A text search, not a parser: it only catches a forgotten or renamed function early. A match
            // inside a string passes here, and the run then says that there is no `run`.
            if text.range(of: #"(?m)^[ \t]*(async[ \t]+)?function[ \t]+run[ \t]*\("#, options: .regularExpression) == nil {
                fail(1, "missing `async function run(ting)`, which Ting calls to start the micro-app")
            }
            guard let name, let description, issues.isEmpty else { return nil }
            var app = MicroApp(id: stem, name: name, description: description, remember: false, input: .none, steps: [],
                               output: MicroApp.Output(targets: []), timeLimit: timeLimit, source: text)
            app.icon = icon
            app.script = MicroAppJavaScript(permissions: permissions)
            return app
        }

        /// A nonempty text value on one line.
        private mutating func line(_ entry: YAMLEntry?) -> String? {
            guard let entry else { return nil }
            guard case .scalar(let s) = entry.value, !s.value.contains(where: \.isNewline),
                  !s.value.trimmingCharacters(in: .whitespaces).isEmpty else {
                fail(entry.value.line, "`\(entry.key)` must be one line of text")
                return nil
            }
            return s.value
        }

        private mutating func permissions(_ entry: YAMLEntry) -> [MicroAppPermission] {
            guard case .sequence(let items, _) = entry.value else {
                fail(entry.value.line, "`permissions` must be a list, such as `[clipboard.read]`, or `[]` for none")
                return []
            }
            var result: [MicroAppPermission] = []
            for item in items {
                guard case .scalar(let s) = item, let permission = MicroAppPermission(rawValue: s.value) else {
                    let shown = if case .scalar(let s) = item { "`\(s.value)`" } else { "this value" }
                    fail(item.line, "`permissions`: \(shown) is not a permission; allowed: \(MicroAppPermission.allCases.map(\.rawValue).joined(separator: ", "))")
                    continue
                }
                if result.contains(permission) {
                    fail(item.line, "`permissions`: `\(permission.rawValue)` is listed twice")
                } else {
                    result.append(permission)
                }
            }
            return result
        }
    }
}

// ==============================================================================
// Requests of a running script
// ==============================================================================

/// Why Ting refused or could not do what a script asked. The script gets it as an error with `code`.
public struct MicroAppScriptError: Error, Equatable, Sendable, CustomStringConvertible {
    public enum Code: String, Sendable, CaseIterable {
        /// The file does not list the permission.
        case permissionDenied = "permission_denied"
        case invalidArgument = "invalid_argument"
        /// Too many calls at once, a second question, or a value that is too large.
        case limitExceeded = "limit_exceeded"
        /// This Ting cannot do it now.
        case unavailable
        case failed
    }

    public var code: Code
    public var message: String
    public var description: String { message }

    public init(_ code: Code, _ message: String) {
        self.code = code
        self.message = message
    }
}

/// One checked request of a script. The JavaScript side is never trusted: whatever it sends, only a
/// listed permission and well-formed arguments become a request that Ting carries out.
public enum MicroAppScriptRequest: Equatable, Sendable {
    case builtin(MicroAppBuiltinRequest)
    case readClipboard
    case writeClipboard(String)
    /// `ask` answers with the text. `choose` answers with the index of the item: the values stay in
    /// JavaScript, so they can be of any type and equal ones stay different items.
    case interact(MicroAppInteraction)
    case show(text: String, style: MicroApp.OutputStyle)
    case notify(title: String, message: String)

    public static let maxChoices = 1000

    public static func parse(method: String, json: String, permissions: [MicroAppPermission], title: String) throws -> MicroAppScriptRequest {
        try parse(method: method, argument: try? JSONSerialization.jsonObject(with: Data(json.utf8)), permissions: permissions, title: title)
    }

    /// `method` and `argument`, a value of `JSONSerialization`, come from the process of the script.
    /// `title` is the name of the micro-app, for a notification without its own title.
    public static func parse(method: String, argument: Any?, permissions: [MicroAppPermission], title: String) throws -> MicroAppScriptRequest {
        guard let object = argument as? [String: Any] else {
            throw MicroAppScriptError(.invalidArgument, "\(method): the argument must be an object")
        }
        let fields = Fields(method: method, object: object)
        func need(_ permission: MicroAppPermission) throws {
            guard permissions.contains(permission) else {
                throw MicroAppScriptError(.permissionDenied, "`\(permission.rawValue)` is not in the `permissions` of this file")
            }
        }
        switch method {
        case "call":
            try fields.allow(["name", "args"])
            let name = try fields.text("name")
            guard let call = MicroAppBuiltinCall(rawValue: name), let permission = MicroAppPermission(rawValue: name) else {
                let known = MicroAppBuiltinCall.allCases.map(\.rawValue).joined(separator: ", ")
                throw MicroAppScriptError(.invalidArgument, "ting.call: there is no call `\(name)`; use one of: \(known)")
            }
            try need(permission)
            var arguments: [String: String] = [:]
            if let value = object["args"] {
                guard let args = value as? [String: Any] else {
                    throw MicroAppScriptError(.invalidArgument, "\(name): the arguments must be an object")
                }
                let inner = Fields(method: name, object: args)
                try inner.allow(call.descriptor.params.map(\.name))
                for key in args.keys { arguments[key] = try inner.text(key) }
            }
            do {
                // No default text as in a step: a script has no input.
                return .builtin(try call.request(arguments: arguments, input: ""))
            } catch let error as MicroAppBuiltinCall.InvalidArgument {
                throw MicroAppScriptError(.invalidArgument, error.description)
            }
        case "clipboard.read":
            try need(.clipboardRead)
            try fields.allow([])
            return .readClipboard
        case "clipboard.write":
            try need(.clipboardWrite)
            try fields.allow(["text"])
            return .writeClipboard(try fields.text("text"))
        case "ask":
            try fields.allow(["title", "default", "placeholder", "multiline", "required"])
            return .interact(.ask(prompt: try fields.text("title"),
                                  defaultValue: try fields.text("default", or: ""),
                                  placeholder: try fields.text("placeholder", or: ""),
                                  multiline: try fields.bool("multiline", or: false),
                                  required: try fields.bool("required", or: true)))
        case "choose":
            try fields.allow(["title", "items"])
            guard let items = object["items"] as? [Any], !items.isEmpty else {
                throw MicroAppScriptError(.invalidArgument, "choose: `items` must be a list with at least one item")
            }
            guard items.count <= maxChoices else {
                throw MicroAppScriptError(.limitExceeded, "choose: at most \(maxChoices) items")
            }
            let choices = try items.enumerated().map { index, item in
                let row = Fields(method: "choose item \(index + 1)", object: item as? [String: Any] ?? [:])
                try row.allow(["title", "subtitle"])
                let title = try row.text("title")
                guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw MicroAppScriptError(.invalidArgument, "choose item \(index + 1): `title` must not be empty")
                }
                return MicroAppInteraction.Choice(id: index, title: title, subtitle: try row.optionalText("subtitle"), value: String(index))
            }
            return .interact(.choose(prompt: try fields.text("title", or: ""), choices: choices))
        case "show":
            try fields.allow(["text", "style"])
            let style = try fields.text("style", or: MicroApp.OutputStyle.markdown.rawValue)
            guard let parsed = MicroApp.OutputStyle(rawValue: style) else {
                let known = MicroApp.OutputStyle.allCases.map(\.rawValue).joined(separator: ", ")
                throw MicroAppScriptError(.invalidArgument, "show: `style` must be one of: \(known)")
            }
            return .show(text: try fields.text("text"), style: parsed)
        case "notify":
            try need(.notify)
            try fields.allow(["title", "message"])
            return .notify(title: try fields.text("title", or: title), message: try fields.text("message"))
        default:
            throw MicroAppScriptError(.invalidArgument, "there is no `ting.\(method)`")
        }
    }

    /// The fields of one argument object. The messages name a field but never quote its value, which
    /// can be the person's text.
    private struct Fields {
        let method: String
        let object: [String: Any]

        func allow(_ names: [String]) throws {
            guard let unknown = object.keys.sorted().first(where: { !names.contains($0) }) else { return }
            throw MicroAppScriptError(.invalidArgument, "\(method): unknown field `\(unknown)`"
                + (names.isEmpty ? "" : "; allowed: \(names.joined(separator: ", "))"))
        }

        func optionalText(_ name: String) throws -> String? {
            guard let value = object[name] else { return nil }
            guard let text = value as? String else {
                throw MicroAppScriptError(.invalidArgument, "\(method): `\(name)` must be a string")
            }
            return text
        }

        func text(_ name: String, or fallback: String? = nil) throws -> String {
            if let text = try optionalText(name) ?? fallback { return text }
            throw MicroAppScriptError(.invalidArgument, "\(method): missing `\(name)`")
        }

        func bool(_ name: String, or fallback: Bool) throws -> Bool {
            guard let value = object[name] else { return fallback }
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
                throw MicroAppScriptError(.invalidArgument, "\(method): `\(name)` must be true or false")
            }
            return number.boolValue
        }
    }
}

extension MicroAppBuiltinRequest {
    /// Whether the handler answers with JSON. One translation is plain text.
    public var answersJSON: Bool {
        switch self {
        case .lingvaLanguages: true
        case .lingvaTranslate(_, _, let to): to == nil
        }
    }
}

/// What a script that ended well leaves on screen: nothing, or the last text it gave to `ting.show`.
public struct MicroAppScriptOutput: Equatable, Sendable {
    public var text: String?
    public var style: MicroApp.OutputStyle

    public init(text: String? = nil, style: MicroApp.OutputStyle = .markdown) {
        self.text = text
        self.style = style
    }
}
