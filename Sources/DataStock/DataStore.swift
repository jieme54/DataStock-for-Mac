import Combine
import Foundation

final class DataStore: ObservableObject {
    @Published var jobs: [SyncJob] = []
    @Published var settings = AppSettings()
    @Published var logs: [SyncLogEntry] = []
    @Published var runningJobIDs: Set<UUID> = []
    @Published var runningJobModes: [UUID: SyncRunMode] = [:]

    private let engine = SyncEngine()
    private let queue = DispatchQueue(label: "DataStock.SyncQueue", qos: .utility)
    private let applicationSupportURL: URL
    private let snapshotURL: URL

    init() {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DataStock", isDirectory: true)
        applicationSupportURL = root
        snapshotURL = root.appendingPathComponent("DataStock.json")
        load()
        settings.launchAtLogin = LaunchAtLoginManager.isEnabled
        initializeLanguage()
    }

    var language: AppLanguage {
        AppLanguage.fromCode(settings.languageCode) ?? .fallback
    }

    func t(_ key: L10n.Key, _ arguments: CVarArg...) -> String {
        L10n.text(key, language: language, arguments: arguments)
    }

    func addJob() -> UUID {
        var job = SyncJob()
        job.name = suggestedJobName()
        jobs.append(job)
        save()
        return job.id
    }

    func deleteJob(id: UUID) {
        jobs.removeAll { $0.id == id }
        save()
    }

    func moveJob(id: UUID, toIndex destinationIndex: Int, saveImmediately: Bool = true) {
        guard let sourceIndex = jobs.firstIndex(where: { $0.id == id }),
              sourceIndex != destinationIndex else {
            return
        }

        let movedJob = jobs.remove(at: sourceIndex)
        let insertionIndex = min(max(destinationIndex, 0), jobs.count)
        jobs.insert(movedJob, at: insertionIndex)

        if saveImmediately {
            save()
        }
    }

    func save() {
        do {
            try FileManager.default.createDirectory(at: applicationSupportURL, withIntermediateDirectories: true)
            let snapshot = DataSnapshot(jobs: jobs, settings: settings)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(snapshot).write(to: snapshotURL, options: [.atomic])
        } catch {
            appendLog(level: .error, message: L10n.text(.saveSettingsErrorFormat, language: language, error.localizedDescription))
        }
    }

    func runAll() {
        for job in jobs where job.canRun {
            run(jobID: job.id, triggeredByScheduleKey: nil)
        }
    }

    func run(jobID: UUID, mode: SyncRunMode = .synchronize, triggeredByScheduleKey: String? = nil) {
        guard let jobIndex = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        guard !runningJobIDs.contains(jobID) else { return }

        let job = jobs[jobIndex]
        guard job.canRun else {
            appendLog(job: job, level: .warning, message: L10n.text(.notReadyMessage, language: language))
            return
        }

        runningJobIDs.insert(jobID)
        runningJobModes[jobID] = mode
        if let triggeredByScheduleKey {
            jobs[jobIndex].lastScheduledRunKey = triggeredByScheduleKey
            save()
        }

        queue.async { [weak self] in
            guard let self else { return }
            do {
                let report = try self.engine.synchronize(job: job, mode: mode) { entry in
                    DispatchQueue.main.async {
                        self.logs.insert(entry, at: 0)
                        self.trimLogs()
                    }
                }

                DispatchQueue.main.async {
                    self.finish(jobID: jobID, succeeded: true, message: report.summary)
                }
            } catch {
                DispatchQueue.main.async {
                    self.appendLog(job: job, level: .error, message: error.localizedDescription)
                    self.finish(jobID: jobID, succeeded: false, message: error.localizedDescription)
                }
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLoginManager.setEnabled(enabled)
            settings.launchAtLogin = LaunchAtLoginManager.isEnabled
            settings.lastLaunchAtLoginError = nil
            save()
        } catch {
            settings.launchAtLogin = LaunchAtLoginManager.isEnabled
            settings.lastLaunchAtLoginError = error.localizedDescription
            appendLog(level: .error, message: L10n.text(.launchAtLoginErrorFormat, language: language, error.localizedDescription))
            save()
        }
    }

    func setLanguage(_ language: AppLanguage) {
        guard language != self.language else { return }

        var updatedSettings = settings
        updatedSettings.languageCode = language.rawValue
        settings = updatedSettings
        L10n.currentLanguage = language
        save()
        NotificationCenter.default.post(name: .dataStockLanguageDidChange, object: language)
    }

    func appendLog(job: SyncJob? = nil, level: SyncLogLevel, message: String) {
        logs.insert(SyncLogEntry(jobID: job?.id, jobName: job?.name, level: level, message: message), at: 0)
        trimLogs()
    }

    private func finish(jobID: UUID, succeeded: Bool, message: String) {
        if let index = jobs.firstIndex(where: { $0.id == jobID }) {
            let finishedAt = Date()
            jobs[index].lastRunDate = finishedAt
            jobs[index].lastRunSucceeded = succeeded
            jobs[index].lastRunMessage = message
            jobs[index].history.insert(SyncHistoryEntry(date: finishedAt, succeeded: succeeded, message: message), at: 0)
            if jobs[index].history.count > 50 {
                jobs[index].history.removeLast(jobs[index].history.count - 50)
            }
        }
        runningJobIDs.remove(jobID)
        runningJobModes.removeValue(forKey: jobID)
        save()
    }

    private func load() {
        do {
            guard FileManager.default.fileExists(atPath: snapshotURL.path) else { return }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let snapshot = try decoder.decode(DataSnapshot.self, from: Data(contentsOf: snapshotURL))
            jobs = snapshot.jobs
            settings = snapshot.settings
        } catch {
            appendLog(level: .error, message: L10n.text(.loadSettingsErrorFormat, language: language, error.localizedDescription))
        }
    }

    private func initializeLanguage() {
        let needsInitialLanguage = AppLanguage.fromCode(settings.languageCode) == nil
        let resolvedLanguage = AppLanguage.fromCode(settings.languageCode)
            ?? AppLanguage.fromCode(UserDefaults.standard.string(forKey: "DataStock.SelectedLanguage"))
            ?? .defaultForSystem()

        var updatedSettings = settings
        updatedSettings.languageCode = resolvedLanguage.rawValue
        settings = updatedSettings
        L10n.currentLanguage = resolvedLanguage

        if needsInitialLanguage {
            save()
        }
    }

    private func trimLogs() {
        if logs.count > 250 {
            logs.removeLast(logs.count - 250)
        }
    }

    private func suggestedJobName() -> String {
        let base = L10n.text(.newBackup, language: language)
        if !jobs.contains(where: { $0.name == base }) {
            return base
        }
        var index = 2
        while jobs.contains(where: { $0.name == "\(base) \(index)" }) {
            index += 1
        }
        return "\(base) \(index)"
    }
}
