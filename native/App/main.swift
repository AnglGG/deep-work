import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let runtime = NativeRuntime(arguments: CommandLine.arguments)
    let delegate = AppDelegate(options: runtime.options, verification: runtime.verification)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
