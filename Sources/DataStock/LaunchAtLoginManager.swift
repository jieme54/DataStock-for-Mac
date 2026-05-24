import Foundation
import ServiceManagement
import Darwin

enum LaunchAtLoginError: LocalizedError {
    case unsupported
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupported:
            return L10n.text(.unsupportedLaunchAtLogin)
        case .commandFailed(let message):
            return message
        }
    }
}

enum LaunchAtLoginManager {
    private static let userLaunchAgentLabel = "com.maximejansen.DataStock.UserLaunchAtLogin"
    private static let legacyLabel = "com.maximejansen.DataStock.LaunchAtLogin"
    private static let bundledLaunchAgentPlistName = "\(legacyLabel).plist"

    @available(macOS 13.0, *)
    private static var bundledLaunchAgent: SMAppService {
        SMAppService.agent(plistName: bundledLaunchAgentPlistName)
    }

    private static var launchAgentsDirectoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
    }

    private static var launchAgentURL: URL {
        launchAgentsDirectoryURL.appendingPathComponent("\(userLaunchAgentLabel).plist")
    }

    static var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }

        return false
    }

    static var statusText: String {
        statusText(language: L10n.currentLanguage)
    }

    static func statusText(language: AppLanguage) -> String {
        if #available(macOS 13.0, *) {
            switch SMAppService.mainApp.status {
            case .enabled:
                return L10n.text(.enabled, language: language)
            case .requiresApproval:
                return L10n.text(.requiresSystemSettingsApproval, language: language)
            case .notFound:
                return L10n.text(.menuBarIconUnavailableUntilPackaged, language: language)
            case .notRegistered:
                return L10n.text(.disabled, language: language)
            @unknown default:
                return L10n.text(.unknownStatus, language: language)
            }
        }

        return L10n.text(.disabled, language: language)
    }

    static func setEnabled(_ enabled: Bool) throws {
        guard #available(macOS 13.0, *) else {
            throw LaunchAtLoginError.unsupported
        }

        cleanupLegacyRegistration()

        if enabled {
            switch SMAppService.mainApp.status {
            case .enabled, .requiresApproval:
                break
            case .notRegistered, .notFound:
                try SMAppService.mainApp.register()
            @unknown default:
                try SMAppService.mainApp.register()
            }
        } else {
            switch SMAppService.mainApp.status {
            case .enabled, .requiresApproval:
                try SMAppService.mainApp.unregister()
            case .notRegistered, .notFound:
                break
            @unknown default:
                try SMAppService.mainApp.unregister()
            }
        }
    }

    static func cleanupLegacyRegistration() {
        if #available(macOS 13.0, *) {
            if bundledLaunchAgent.status == .enabled || bundledLaunchAgent.status == .requiresApproval {
                try? bundledLaunchAgent.unregister()
            }
        }
        removeUserLaunchAgent()
        try? runLaunchctl(["bootout", legacyLaunchdServiceTarget], allowFailure: true)
    }

    private static func removeUserLaunchAgent() {
        try? runLaunchctl(["bootout", launchdServiceTarget], allowFailure: true)
        try? FileManager.default.removeItem(at: launchAgentURL)
    }

    private static var launchdDomain: String {
        "gui/\(getuid())"
    }

    private static var launchdServiceTarget: String {
        "\(launchdDomain)/\(userLaunchAgentLabel)"
    }

    private static var legacyLaunchdServiceTarget: String {
        "\(launchdDomain)/\(legacyLabel)"
    }

    private static func runLaunchctl(_ arguments: [String], allowFailure: Bool = false) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments

        let errorPipe = Pipe()
        process.standardError = errorPipe

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 || allowFailure else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw LaunchAtLoginError.commandFailed(message?.isEmpty == false ? message! : "launchctl a échoué.")
        }
    }
}
