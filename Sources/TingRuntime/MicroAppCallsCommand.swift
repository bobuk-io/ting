import Foundation
import TingCore

/// `ting-micro calls`: what a `call` step can name. It reads the library files and, for the
/// longest `timeout`, the config; it runs no step, reads no stdin and looks up no variable.
enum MicroAppCallsCommand {
    static let usage = "usage: ting-micro calls [NAME] [--json] [--libs DIR]"

    struct Options: Equatable {
        var name: String?
        var json = false
        var libs: String?
    }

    static func parse(_ args: [String]) throws -> Options {
        var options = Options()
        var i = 0
        while i < args.count {
            let argument = args[i]
            i += 1
            switch argument {
            case "--json":
                options.json = true
            case "--libs":
                // An empty path would mean the current folder, and a forgotten folder would take the
                // next option as its name. A folder that starts with `-` can be written `./-name`.
                guard i < args.count, !args[i].isEmpty, !args[i].hasPrefix("-") else {
                    throw MicroAppCLI.UsageError("--libs needs a folder")
                }
                guard options.libs == nil else { throw MicroAppCLI.UsageError("--libs was given twice") }
                options.libs = args[i]
                i += 1
            default:
                guard !argument.hasPrefix("-") else { throw MicroAppCLI.UsageError("unknown option `\(argument)`") }
                guard options.name == nil else { throw MicroAppCLI.UsageError("calls takes one name") }
                options.name = argument
            }
        }
        return options
    }

    static func run(_ args: [String], environment: [String: String] = ProcessInfo.processInfo.environment) -> MicroAppCheckCommand.Outcome {
        do {
            let options = try parse(args)
            if let name = options.name { return try describe(name, options, environment) }

            let (libraries, unreadable) = try readLibraries(options, environment)
            let calls = MicroAppCalls(libraries: libraries, unreadable: unreadable,
                                      maxTimeLimit: MicroAppCLI.configuredMaxTimeLimit(environment: environment))
            let output = try options.json ? [json(calls)] : calls.textLines
            return .init(output: output, errors: calls.problems.map(line),
                         exitCode: calls.problems.isEmpty ? MicroAppCheckCommand.exitOK : MicroAppCheckCommand.exitProblems)
        } catch {
            return .init(output: [], errors: [MicroAppCalls.terminalLine("ting-micro calls: \(error)"), usage],
                         exitCode: MicroAppCheckCommand.exitUsage)
        }
    }

    private static func describe(_ name: String, _ options: Options, _ environment: [String: String]) throws -> MicroAppCheckCommand.Outcome {
        func found(_ call: MicroAppCallDescription) throws -> MicroAppCheckCommand.Outcome {
            let output = try options.json ? [json(call)] : call.textLines
            return .init(output: output, errors: [], exitCode: MicroAppCheckCommand.exitOK)
        }
        func broken(_ issues: [MicroAppIssue]) -> MicroAppCheckCommand.Outcome {
            .init(output: [], errors: issues.map { line(.init($0)) }, exitCode: MicroAppCheckCommand.exitProblems)
        }

        // A name with `:` is never a library, so it needs no profile.
        if MicroAppBuiltinCall.isBuiltinName(name) {
            guard let call = MicroAppBuiltinCall(rawValue: name) else {
                throw MicroAppCLI.UsageError("Ting has no built-in call `\(name)`; it has: "
                    + MicroAppBuiltinCall.allCases.map(\.rawValue).joined(separator: ", "))
            }
            return try found(MicroAppCallDescription(call))
        }
        // The name is only looked up among the files read, never made into a path.
        guard MicroAppLibraries.isName(name) else {
            throw MicroAppCLI.UsageError("`\(name)` is not a library name: use the kebab-case file name without `.yaml`")
        }
        let (libraries, unreadable) = try readLibraries(options, environment)
        // Problems of other libraries do not matter here, unless this one uses them.
        let ownIssues = unreadable.filter { $0.file == MicroAppLibraries.file(for: name) }
        guard ownIssues.isEmpty else { return broken(ownIssues) }
        guard let source = libraries.sources[name] else {
            throw MicroAppCLI.UsageError("no library `\(name)`; `ting-micro calls` lists the names")
        }
        switch MicroAppChecker.checkLibrary(source.text, fileName: source.file, libraries: libraries,
                                            maxTimeLimit: MicroAppCLI.configuredMaxTimeLimit(environment: environment)) {
        case .success(let library): return try found(MicroAppCallDescription(library))
        case .failure(let failure): return broken(failure.issues)
        }
    }

    private static func readLibraries(_ options: Options, _ environment: [String: String]) throws
        -> (libraries: MicroAppLibraries, unreadable: [MicroAppIssue]) {
        let folder = options.libs.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? MicroAppCLI.microFolder(configPath: MicroAppCLI.defaultConfigPath(environment: environment), environment: environment)
                .appendingPathComponent(MicroAppLibraries.folderName, isDirectory: true)
        do {
            return try MicroAppFiles.readLibraries(in: folder)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile && options.libs == nil {
            // A profile without libraries is normal; a folder the caller named must exist.
            return (MicroAppLibraries(), [])
        } catch {
            throw MicroAppCLI.UsageError("cannot read the folder \(folder.path): \(error.localizedDescription)")
        }
    }

    private static func line(_ problem: MicroAppCalls.Problem) -> String {
        MicroAppCalls.terminalLine("\(problem.file):\(problem.line): \(problem.message)")
    }

    private static func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
