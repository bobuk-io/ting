import Foundation

/// What `ting-micro calls` says about one name of a `call` step. Built-in calls come from the
/// descriptors the checker validates with, and libraries from the checked library itself.
public struct MicroAppCallDescription: Equatable, Sendable, Encodable {
    public enum Kind: String, Equatable, Sendable, Encodable {
        case builtin, library
    }

    public struct Param: Equatable, Sendable, Encodable {
        public var name: String
        /// `text`, `choice` or `language`.
        public var type: String
        public var required: Bool
        public var defaultValue: String?
        public var choices: [String]?
        public var summary: String?

        private enum CodingKeys: String, CodingKey {
            case name, type, required, choices, summary
            case defaultValue = "default"
        }
    }

    /// Facts read from the steps, also of nested libraries. Names only: no value is looked up, and
    /// code, prompts and request bodies are left out.
    // TODO: the approval panel has its own summary; share one when it shows nested step kinds too.
    public struct Access: Equatable, Sendable, Encodable {
        /// Without `call`: its steps are listed instead.
        public var steps: [String] = []
        public var builtinCalls: [String] = []
        public var tools: [String] = []
        public var context: [String] = []
        public var environment: [String] = []
        public var keychain: [String] = []
        public var clipboardHistory = false
        public var notes: [String] = []
    }

    public var kind: Kind
    public var name: String
    /// The library file, such as `libs/translate.yaml`; `nil` for a built-in call.
    public var file: String?
    public var description: String
    public var params: [Param]
    public var returns: String
    public var access: Access

    public init(_ call: MicroAppBuiltinCall) {
        let descriptor = call.descriptor
        kind = .builtin
        name = call.rawValue
        description = descriptor.description
        params = descriptor.params.map { Param(name: $0.name, type: $0.kind.rawValue, required: false, summary: $0.summary) }
        returns = descriptor.returns
        access = Access(notes: descriptor.access)
    }

    public init(_ library: MicroAppLibrary) {
        kind = .library
        name = library.name
        file = library.file
        description = library.description
        params = library.params.map { param in
            var choices: [String]?
            if case .choice(let values) = param.kind { choices = values }
            return Param(name: param.name, type: choices == nil ? "text" : "choice", required: param.required,
                         defaultValue: param.defaultValue, choices: choices, summary: param.prompt)
        }
        returns = "The output of its last step; a library declares no type."
        access = Access(library)
    }
}

extension MicroAppCallDescription.Access {
    init(_ library: MicroAppLibrary) {
        let all = library.steps.flattened
        let builtins = MicroAppBuiltinCall.allCases.filter { call in all.contains { $0.builtinCall == call } }
        steps = MicroAppStep.Kind.allCases.filter { kind in kind != .call && all.contains { $0.kind == kind } }.map(\.rawValue)
        builtinCalls = builtins.map(\.rawValue)
        for tool in library.tools + library.steps.requiredTools where !tools.contains(tool) { tools.append(tool) }
        context = library.context.map(\.rawValue)

        var environmentNames: Set<String> = []
        var keychainNames: Set<String> = []
        for step in all {
            var templates = step.templates
            // Without `key`, an `ai` step reads the provider's own variable, which no template shows.
            if case .ai(let ai) = step.action, let key = ai.effectiveKey { templates.append(key) }
            for variable in templates.flatMap(\.variables) {
                switch variable {
                case .env(let name): environmentNames.insert(name)
                case .keychain(let service): keychainNames.insert(service)
                case .clipboard: clipboardHistory = true
                case .input, .param, .step, .context: break
                }
            }
        }
        environment = environmentNames.sorted()
        keychain = keychainNames.sorted()

        if all.contains(where: \.runsProgram) {
            notes.append("Its command, python or swift steps run with your full rights; what they use is not listed here.")
        }
        for access in [MicroAppStep.ChattaStep.Access.read, .write] where all.contains(where: {
            if case .chatta(let chatta) = $0.action { return chatta.access == access }
            return false
        }) {
            notes.append("A chatta step has `access: \(access.rawValue)`.")
        }
        for note in builtins.flatMap(\.descriptor.access) where !notes.contains(note) { notes.append(note) }
    }
}

/// Everything a `call` step can name, and the library files that cannot be called.
public struct MicroAppCalls: Equatable, Sendable, Encodable {
    public struct Problem: Equatable, Sendable, Encodable {
        public var file: String
        public var line: Int
        public var message: String

        public init(_ issue: MicroAppIssue) {
            file = issue.file
            line = issue.line
            message = issue.message
        }
    }

    public var builtin: [MicroAppCallDescription]
    public var libraries: [MicroAppCallDescription] = []
    public var problems: [Problem]

    /// `unreadable`: problems of files that are not in `libraries`, because they could not be read.
    public init(libraries: MicroAppLibraries, unreadable: [MicroAppIssue] = [],
                maxTimeLimit: Int = MicroAppChecker.maxTimeLimit) {
        builtin = MicroAppBuiltinCall.allCases.map { MicroAppCallDescription($0) }
        var issues = unreadable
        for source in libraries.sources.values.sorted(by: { $0.name < $1.name }) {
            switch MicroAppChecker.checkLibrary(source.text, fileName: source.file, libraries: libraries, maxTimeLimit: maxTimeLimit) {
            case .success(let library): self.libraries.append(MicroAppCallDescription(library))
            case .failure(let failure): issues += failure.issues
            }
        }
        problems = issues.sorted { ($0.file, $0.line) < ($1.file, $1.line) }.map { Problem($0) }
    }

    /// Only names under the two headings. An empty group keeps its heading and says nothing that
    /// could be read as a name.
    public var textLines: [String] {
        ["Built-in:"] + builtin.map { "  " + $0.name } + ["", "Libraries:"] + libraries.map { "  " + $0.name }
    }

    /// One terminal line: a double-quoted YAML text can hold escape codes and line breaks.
    public static func terminalLine(_ text: String) -> String {
        var line = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: line.append(" ")
            default: line.append(scalar)
            }
        }
        return String(line)
    }
}

extension MicroAppCallDescription {
    public var textLines: [String] {
        var lines = ["\(name) (\(kind == .builtin ? "built-in" : file ?? "library"))", description, "", "Params:"]
        lines += params.isEmpty ? ["  none"] : params.map { param -> String in
            var facts = [param.type, param.required ? "required" : "optional"]
            if let choices = param.choices { facts.append("one of " + choices.map(MicroAppJSON.quote).joined(separator: ", ")) }
            if let value = param.defaultValue { facts.append("default " + MicroAppJSON.quote(value)) }
            return "  \(param.name): " + facts.joined(separator: ", ") + (param.summary.map { " - " + $0 } ?? "")
        }
        lines += ["", "Returns:", "  " + returns, "", "Access:"]
        let groups = [("steps", access.steps), ("built-in calls", access.builtinCalls), ("tools", access.tools),
                      ("context", access.context), ("environment variables", access.environment), ("keychain items", access.keychain),
                      ("clipboard history", access.clipboardHistory ? ["yes"] : [])]
        lines += groups.filter { !$0.1.isEmpty }.map { "  \($0.0): " + $0.1.joined(separator: ", ") }
        lines += access.notes.map { "  " + $0 }
        return lines.map(MicroAppCalls.terminalLine)
    }
}
