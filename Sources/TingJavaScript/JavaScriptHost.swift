// `ting-micro js-host`: runs or checks one script for Ting, then exits. Only Ting starts it.
//
// Ting trusts nothing that comes from here. It keeps the permissions, the services, the time limit and
// the approved text, and it kills this process when a run is cancelled or takes too long. This side has
// what only the process of the script can do:
// - JavaScript runs on the main thread, whose 8 MB stack leaves room for the limit of the engine.
// - Another thread always reads standard input. Its end means that Ting is gone, so this process exits,
//   also while a script loops.
// - The system counts the processor time and ends the process with SIGXCPU. An interrupt handler of the
//   engine would not do: long native work, such as a huge BigInt, never asks it.
import CQuickJS
import Darwin
import Foundation
import TingCore
import TingRuntime

package enum JavaScriptHost {
    static let memoryLimit = 64 * 1024 * 1024
    static let stackLimit = 1024 * 1024

    private static let inbox = Inbox()
    private static var parentWatch: DispatchSourceProcess?
    /// Bytes of the console sent so far. Ting shows only the first `consoleLimit`.
    private static var logged = 0
    // Only on the main thread.
    /// Calls written to Ting whose answer has not been taken from the inbox.
    private static var outstanding = 0
    /// Answers of this process to calls that Ting never got. Not in the inbox, whose limit is for Ting.
    private static var refusals: [Data] = []
    private static var refusalsTaken = 0

    /// Must be called on the main thread.
    package static func main() -> Never {
        precondition(pthread_main_np() == 1, "the engine needs the stack of the main thread")
        guard isatty(STDIN_FILENO) == 0 else {
            FileHandle.standardError.write(Data("ting-micro: Ting starts `js-host` itself\n".utf8))
            exit(2)
        }
        // A parent can hand down ignored or blocked signals; the limits below need the defaults.
        for number in [SIGPIPE, SIGTERM, SIGXCPU] { signal(number, SIG_DFL) }
        var none = sigset_t()
        sigemptyset(&none)
        sigprocmask(SIG_SETMASK, &none, nil)
        let seconds = rlim_t(MicroAppJavaScriptHelper.processorSeconds)
        var limit = rlimit(rlim_cur: seconds, rlim_max: seconds)
        guard setrlimit(RLIMIT_CPU, &limit) == 0 else {
            fail("JavaScript could not start: no processor time limit (\(String(cString: strerror(errno))))")
        }
        exitWithParent()
        Thread.detachNewThread { read() }
        run(inbox.next())
    }

    // MARK: The parent

    /// The end of standard input says the same. This is for a pipe that another child of Ting has
    /// inherited and keeps open.
    private static func exitWithParent() {
        let parent = getppid()
        let watch = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .global())
        watch.setEventHandler { _exit(0) }
        watch.resume()
        parentWatch = watch
        // It can have ended before the watch began.
        if getppid() != parent { _exit(0) }
    }

    /// On its own thread, for as long as the process lives.
    private static func read() {
        var lines = MicroAppLineBuffer()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = Darwin.read(STDIN_FILENO, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0, let complete = lines.feed(buffer[..<count]) else { _exit(0) }
            complete.forEach(inbox.add)
        }
    }

    /// The first message, then at most one answer for each call that waits. More than that is not from
    /// Ting's protocol, and would pile up while a script is busy.
    private final class Inbox: @unchecked Sendable {
        private let condition = NSCondition()
        private var lines: [Data] = []

        func add(_ line: Data) {
            condition.lock()
            guard lines.count <= MicroAppJavaScriptEngine.maxPendingCalls else { _exit(1) }
            lines.append(line)
            condition.signal()
            condition.unlock()
        }

        func next() -> Data {
            condition.lock()
            defer { condition.unlock() }
            while lines.isEmpty { condition.wait() }
            return lines.removeFirst()
        }
    }

    // MARK: The script

    private static func run(_ line: Data) -> Never {
        guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              message["jsonrpc"] as? String == "2.0", let method = message["method"] as? String,
              // Nothing but these two may reach the engine: another method must never run the file.
              [MicroAppJavaScriptHelper.runMethod, MicroAppJavaScriptHelper.checkMethod].contains(method),
              let params = message["params"] as? [String: Any],
              params["version"] as? Int == MicroAppJavaScriptHelper.version,
              let file = params["file"] as? String, let source = params["source"] as? String else {
            // A running Ting whose app was replaced by another version finds that version's helper.
            fail("JavaScript could not start: this helper belongs to another version of Ting; restart Ting")
        }
        let callbacks = ting_js_callbacks(
            send: { id, method, methodLength, json, jsonLength in
                JavaScriptHost.send(id, JavaScriptHost.data(method, methodLength), JavaScriptHost.data(json, jsonLength))
            },
            log: { text, length in JavaScriptHost.log(text, length) },
            finish: { ok, json, length in
                if ok { JavaScriptHost.succeed() }
                JavaScriptHost.fail(json: JavaScriptHost.data(json, length))
            })
        guard ting_js_start(memoryLimit, stackLimit, callbacks, javaScriptPrelude, javaScriptPrelude.utf8.count) else {
            fail("JavaScript could not start")
        }
        // The whole file: the metadata is a comment, so the lines of an error are those of the file.
        // An error has ended the process already.
        let parseOnly = method == MicroAppJavaScriptHelper.checkMethod
        _ = source.withCString { ting_js_evaluate($0, source.utf8.count, file, parseOnly) }
        if parseOnly { succeed() }
        ting_js_call("start", "", 0)
        while true {
            ting_js_run_jobs()
            // Ends the process unless a call waits for its answer.
            ting_js_call("turnEnded", "", 0)
            let answer = nextAnswer()
            answer.withUnsafeBytes { bytes in
                ting_js_call("receive", bytes.bindMemory(to: CChar.self).baseAddress, bytes.count)
            }
        }
    }

    private static func data(_ text: UnsafePointer<CChar>?, _ length: Int) -> Data {
        text.map { Data(bytes: $0, count: length) } ?? Data()
    }

    private static func nextAnswer() -> Data {
        if refusalsTaken < refusals.count {
            defer { refusalsTaken += 1 }
            return refusals[refusalsTaken]
        }
        refusals = []
        refusalsTaken = 0
        let answer = inbox.next()
        outstanding -= 1
        return answer
    }

    private static func send(_ id: Int32, _ method: Data, _ json: Data) {
        // Counted here, where no answer is taken while JavaScript runs. Ting may have answered the first
        // calls before the last one arrives, so its own check would let a different number pass each time.
        if outstanding >= MicroAppJavaScriptEngine.maxPendingCalls {
            refuse(id, MicroAppScriptError(.limitExceeded, "more than \(MicroAppJavaScriptEngine.maxPendingCalls) calls at once; `await` some of them first"))
            return
        }
        var line = Data(#"{"jsonrpc":"2.0","id":\#(id),"method":""#.utf8)
        line += method + Data(#"","params":"#.utf8) + json + Data("}".utf8)
        let name = String(decoding: method, as: UTF8.self)
        // Refused here, because Ting would have to end the run: it cannot answer a line it cannot read.
        // The whole line is parsed, as Ting does it: the argument alone is nested one level less.
        if line.count > MicroAppJavaScriptHelper.messageLimit {
            refuse(id, MicroAppScriptError(.limitExceeded, "the argument of `\(name)` is too large"))
        } else if (try? JSONSerialization.jsonObject(with: line)) == nil {
            refuse(id, MicroAppScriptError(.invalidArgument, "\(name): the argument is nested too deeply or has broken text, such as half of an emoji"))
        } else {
            write(line)
            outstanding += 1
        }
    }

    /// Later, as every other answer: never into JavaScript that is running.
    private static func refuse(_ id: Int32, _ error: MicroAppScriptError) {
        refusals.append(MicroAppJavaScriptHelper.answer(Int(id), .failure(error)))
    }

    private static func log(_ text: UnsafePointer<CChar>?, _ length: Int) {
        let limit = MicroAppJavaScriptEngine.consoleLimit
        guard logged <= limit else { return }
        logged += length + 1
        // One byte over the limit, so that Ting sees that the console was cut.
        let shown = String(decoding: data(text, min(length, limit + 1)), as: UTF8.self)
        write(MicroAppJavaScriptHelper.notification("log", params: #"{"text":\#(MicroAppJSON.quote(shown))}"#))
    }

    // MARK: The end

    private static func succeed() -> Never {
        write(MicroAppJavaScriptHelper.notification("finished", params: "{}"))
        _exit(0)
    }

    private static func fail(_ message: String) -> Never {
        fail(json: Data(#"{"message":\#(MicroAppJSON.quote(message))}"#.utf8))
    }

    private static func fail(json: Data) -> Never {
        let readable = (try? JSONSerialization.jsonObject(with: json)) is [String: Any]
        // Empty when even the description of the error failed, which is what a full heap does.
        let params = readable ? String(decoding: json, as: UTF8.self) : #"{"message":"the script failed, probably out of memory"}"#
        write(MicroAppJavaScriptHelper.notification("failed", params: params))
        _exit(0)
    }

    /// Waits while Ting is busy. Ting reads until the run ends, and its end ends this process.
    private static func write(_ line: Data) {
        guard MicroAppJavaScriptHelper.write(line, to: STDOUT_FILENO) else { _exit(0) }
    }
}
