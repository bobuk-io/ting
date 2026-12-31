import Darwin
import TingJavaScript
import TingRuntime

@main
struct TingMicroMain {
    // On the main actor, and so on the main thread, where `js-host` needs to be.
    @MainActor
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments == ["js-host"] { JavaScriptHost.main() }
        exit(await MicroAppCLI.main(arguments))
    }
}
