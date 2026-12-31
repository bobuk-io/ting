// Starts `ting-micro js-host` and holds what both sides of its pipes agree on.
//
// The messages are a small part of JSON-RPC 2.0, one JSON object on each line:
// - Ting sends `run` or `check` with the file, then one answer for each call.
// - The helper sends a request for each `ting` call, `log` for the console, and `finished` or `failed`.
//
// This is not BobukKit's `ChildProcess`, which gives the output after the end of the program: here both
// sides talk while it runs.
import Darwin
import Foundation
import TingCore

package enum MicroAppJavaScriptHelper {
    /// Raise it with every change of the messages.
    package static let version = 1
    /// Bytes of one line, in both directions.
    package static let messageLimit = 1_048_576
    /// Processor time of the whole helper; waiting for an answer takes none.
    package static let processorSeconds = 5
    package static let runMethod = "run"
    package static let checkMethod = "check"

    /// `ting-micro` next to the running executable: in Ting.app and in the build folder.
    package static var executable: URL? {
        Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("ting-micro")
    }

    // MARK: Messages

    package static func notification(_ method: String, params: String) -> Data {
        Data(#"{"jsonrpc":"2.0","method":"\#(method)","params":\#(params)}"#.utf8)
    }

    static func start(_ method: String, file: String, source: String) -> Data {
        notification(method, params: #"{"version":\#(version),"file":\#(MicroAppJSON.quote(file)),"source":\#(MicroAppJSON.quote(source))}"#)
    }

    /// `result` is JSON, or empty for `undefined`. A failure always fits into a message; the caller checks a success.
    package static func answer(_ id: Int, _ result: Result<String, MicroAppScriptError>) -> Data {
        switch result {
        case .success(let json):
            // A line feed in JSON can only be space between its parts: inside a string it is escaped.
            let line = json.isEmpty ? "null" : String(decoding: json.utf8.map { $0 == 0x0A ? 0x20 : $0 }, as: UTF8.self)
            return Data(#"{"jsonrpc":"2.0","id":\#(id),"result":\#(line)}"#.utf8)
        case .failure(let error):
            // The code of JSON-RPC is a number, so the name that a script sees is in `data`.
            func line(_ message: String) -> Data {
                Data(#"{"jsonrpc":"2.0","id":\#(id),"error":{"code":-32000,"message":\#(MicroAppJSON.quote(message)),"data":{"code":"\#(error.code.rawValue)"}}}"#.utf8)
            }
            let whole = line(error.message)
            guard whole.count > messageLimit else { return whole }
            // A message can repeat text of the script, such as a wrong name. Counted in scalars, because
            // one Character can have any number of combining marks.
            return line(String(String.UnicodeScalarView(error.message.unicodeScalars.prefix(8000))) + "…")
        }
    }

    // MARK: The process

    struct Running {
        let process: Process
        let input: FileHandle
        let output: FileHandle
    }

    /// `ended` hears the end of the process on some thread: the signal that ended it, or its exit code.
    static func launch(_ executable: URL?, ended: (@Sendable (_ signal: Int32?, _ code: Int32) -> Void)? = nil) throws -> Running {
        guard let executable else { throw CocoaError(.fileNoSuchFile) }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = executable
        process.arguments = ["js-host"]
        // A script has no use for them, and an environment can hold secrets.
        process.environment = [:]
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Another child of Ting that kept these open would hide the end of either side from the other.
        for handle in [input.fileHandleForReading, input.fileHandleForWriting, output.fileHandleForReading, output.fileHandleForWriting] {
            guard fcntl(handle.fileDescriptor, F_SETFD, FD_CLOEXEC) != -1 else { throw POSIXError(.EIO) }
        }
        // Writing to a helper that is gone gives an error instead of ending Ting.
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { throw POSIXError(.EIO) }
        if let ended {
            process.terminationHandler = { process in
                ended(process.terminationReason == .uncaughtSignal ? process.terminationStatus : nil, process.terminationStatus)
            }
        }
        try process.run()
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        return Running(process: process, input: input.fileHandleForWriting, output: output.fileHandleForReading)
    }

    /// Writes a line and waits until the pipe has taken it; false when the other side is gone.
    package static func write(_ line: Data, to descriptor: Int32) -> Bool {
        (line + [0x0A]).withUnsafeBytes { bytes in
            var rest = bytes[...]
            while !rest.isEmpty {
                let count = Darwin.write(descriptor, UnsafeRawBufferPointer(rebasing: rest).baseAddress, rest.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                rest = rest.dropFirst(count)
            }
            return true
        }
    }

    /// Why a helper ended without a last message.
    static func failure(signal: Int32?, code: Int32) -> String {
        switch signal {
        case SIGXCPU?: "the script used more than \(processorSeconds) seconds of processor time"
        case let signal?: "JavaScript stopped unexpectedly (signal \(signal))"
        case nil: "JavaScript stopped unexpectedly (exit code \(code))"
        }
    }
}

/// Puts the bytes of a pipe together into lines, and never keeps more than one message.
package struct MicroAppLineBuffer {
    private var line = Data()

    package init() {}

    /// The lines that `bytes` completes, without their ends; `nil` when one is longer than the limit.
    package mutating func feed(_ bytes: ArraySlice<UInt8>) -> [Data]? {
        var lines: [Data] = []
        var rest = bytes
        while !rest.isEmpty {
            let end = rest.firstIndex(of: 0x0A)
            let part = rest[..<(end ?? rest.endIndex)]
            guard line.count + part.count <= MicroAppJavaScriptHelper.messageLimit else { return nil }
            line.append(contentsOf: part)
            guard let end else { break }
            lines.append(line)
            line = Data()
            rest = rest[(end + 1)...]
        }
        return lines
    }
}

/// The JavaScript syntax check of `ting-micro check` and `Ting --check`. It parses and runs nothing.
package enum MicroAppJavaScriptSyntax {
    /// Waits for the helper, whose processor time is limited.
    package static func issue(_ source: String, _ file: String, helper: URL? = MicroAppJavaScriptHelper.executable) -> MicroAppIssue? {
        // A check that could not run must never look like a good file.
        func unchecked(_ reason: String) -> MicroAppIssue {
            MicroAppIssue(file: file, line: 1, message: "the JavaScript syntax was not checked: \(reason)")
        }
        let request = MicroAppJavaScriptHelper.start(MicroAppJavaScriptHelper.checkMethod, file: file, source: source)
        guard request.count <= MicroAppJavaScriptHelper.messageLimit else { return unchecked("the file is too large") }
        let running: MicroAppJavaScriptHelper.Running
        do { running = try MicroAppJavaScriptHelper.launch(helper) } catch {
            return unchecked("`ting-micro` did not start")
        }
        // The input stays open until the answer is here: its end tells the helper to exit.
        _ = MicroAppJavaScriptHelper.write(request, to: running.input.fileDescriptor)
        let output = running.output.readDataToEndOfFile()
        try? running.input.close()
        running.process.waitUntilExit()
        guard let message = (try? JSONSerialization.jsonObject(with: output)) as? [String: Any], let method = message["method"] as? String else {
            let signal = running.process.terminationReason == .uncaughtSignal ? running.process.terminationStatus : nil
            return unchecked(MicroAppJavaScriptHelper.failure(signal: signal, code: running.process.terminationStatus))
        }
        if method == "finished" { return nil }
        let failure = Failure(message["params"], file: file, source: source)
        return MicroAppIssue(file: file, line: failure.line ?? 1, message: failure.message)
    }

    /// What the helper says about an error, with its place in the file.
    struct Failure {
        var message = "unknown error"
        var line: Int?

        init(_ params: Any?, file: String, source: String) {
            let info = params as? [String: Any] ?? [:]
            if let text = info["message"] as? String { message = String(text.prefix(8000)) }
            // The first place in the file itself; the frames above it can be those of the prelude.
            let stack = info["stack"] as? String ?? ""
            guard let place = stack.range(of: NSRegularExpression.escapedPattern(for: file) + ":[0-9]+", options: .regularExpression),
                  let line = Int(stack[place].dropFirst(file.count + 1)), line > 0 else { return }
            self.line = line
            message = moduleHint(source, line: line, message: message) ?? message
        }
    }

    /// A clearer message for a syntax error on a line with `import` or `export`: a script is one file.
    static func moduleHint(_ source: String, line: Int, message: String) -> String? {
        guard message.hasPrefix("SyntaxError") else { return nil }
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.indices.contains(line - 1),
              lines[line - 1].range(of: #"^[ \t]*(import|export)\b"#, options: .regularExpression) != nil else { return nil }
        return "a JavaScript micro-app is one file: `import` and `export` are not available"
    }
}
