import AppKit
import Darwin

private var delegate: AppDelegate?

let launchedAtLogin = CommandLine.arguments.contains("--launched-at-login")

if launchedAtLogin, let bundleIdentifier = Bundle.main.bundleIdentifier {
    let currentProcessIdentifier = ProcessInfo.processInfo.processIdentifier
    let anotherCopyIsRunning = NSRunningApplication
        .runningApplications(withBundleIdentifier: bundleIdentifier)
        .contains { application in
            application.processIdentifier != currentProcessIdentifier && !application.isTerminated
        }

    if anotherCopyIsRunning {
        exit(EXIT_SUCCESS)
    }
}

delegate = AppDelegate(openWindowOnLaunch: !launchedAtLogin)

let app = NSApplication.shared
app.delegate = delegate
app.setActivationPolicy(launchedAtLogin ? .accessory : .regular)
app.run()
