import Foundation

struct ClockTime: Codable, Hashable, Identifiable, Comparable {
    var hour: Int
    var minute: Int

    var id: String { formatted }

    var formatted: String {
        String(format: "%02d:%02d", hour, minute)
    }

    static func < (lhs: ClockTime, rhs: ClockTime) -> Bool {
        lhs.hour == rhs.hour ? lhs.minute < rhs.minute : lhs.hour < rhs.hour
    }
}

enum SyncSourceKind: String, CaseIterable, Codable, Identifiable {
    case folder
    case file

    var id: String { rawValue }

    var label: String {
        label(language: L10n.currentLanguage)
    }

    func label(language: AppLanguage) -> String {
        switch self {
        case .folder: L10n.text(.folder, language: language)
        case .file: L10n.text(.file, language: language)
        }
    }
}

enum SyncRunMode: String, CaseIterable, Codable, Identifiable {
    case synchronize
    case transfer

    var id: String { rawValue }

    var label: String {
        label(language: L10n.currentLanguage)
    }

    func label(language: AppLanguage) -> String {
        switch self {
        case .synchronize: L10n.text(.syncModeSynchronize, language: language)
        case .transfer: L10n.text(.syncModeTransfer, language: language)
        }
    }
}

struct SyncDestination: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var path: String
    var isEnabled: Bool = true
}

struct SyncExclusion: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var relativePath: String
}

enum ScheduleKind: String, CaseIterable, Codable, Identifiable {
    case manual
    case daily
    case weekly
    case monthly
    case everyNDays
    case customWeekdays

    var id: String { rawValue }

    var label: String {
        label(language: L10n.currentLanguage)
    }

    func label(language: AppLanguage) -> String {
        switch self {
        case .manual: L10n.text(.manualOnly, language: language)
        case .daily: L10n.text(.scheduleDaily, language: language)
        case .weekly: L10n.text(.scheduleWeekly, language: language)
        case .monthly: L10n.text(.scheduleMonthly, language: language)
        case .everyNDays: L10n.text(.scheduleEveryNDays, language: language)
        case .customWeekdays: L10n.text(.scheduleWeekly, language: language)
        }
    }
}

enum ScheduleIntervalUnit: String, CaseIterable, Codable, Identifiable {
    case day
    case week
    case month

    var id: String { rawValue }

    var label: String {
        label(language: L10n.currentLanguage)
    }

    func label(language: AppLanguage) -> String {
        switch self {
        case .day: L10n.text(.days, language: language)
        case .week: L10n.text(.weeks, language: language)
        case .month: L10n.text(.months, language: language)
        }
    }

}

struct SyncSchedule: Codable, Equatable {
    var isEnabled: Bool = false
    var runMode: SyncRunMode = .synchronize
    var kind: ScheduleKind = .manual
    var times: [ClockTime] = [ClockTime(hour: 9, minute: 0)]
    var weekdays: Set<Int> = [2]
    var dayOfMonth: Int = 1
    var intervalDays: Int = 2
    var intervalUnit: ScheduleIntervalUnit = .day
    var anchorDate: Date = Date()

    init() {}

    func runKey(at date: Date, calendar: Calendar = .current) -> String? {
        guard isEnabled, kind != .manual else { return nil }

        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: date)
        guard let hour = components.hour,
              let minute = components.minute,
              times.contains(ClockTime(hour: hour, minute: minute)) else {
            return nil
        }

        switch kind {
        case .manual:
            return nil
        case .daily:
            break
        case .weekly, .customWeekdays:
            guard let weekday = components.weekday, weekdays.contains(weekday) else { return nil }
        case .monthly:
            guard let day = components.day else { return nil }
            let effectiveDay = effectiveDayOfMonth(for: date, calendar: calendar)
            guard day == effectiveDay else { return nil }
        case .everyNDays:
            let interval = max(intervalDays, 1)
            switch intervalUnit {
            case .day:
                let start = calendar.startOfDay(for: anchorDate)
                let today = calendar.startOfDay(for: date)
                guard let days = calendar.dateComponents([.day], from: start, to: today).day,
                      days >= 0,
                      days % interval == 0 else {
                    return nil
                }
            case .week:
                guard let weekday = components.weekday, weekdays.contains(weekday) else { return nil }
                let anchorWeek = calendar.dateInterval(of: .weekOfYear, for: anchorDate)?.start ?? calendar.startOfDay(for: anchorDate)
                let currentWeek = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
                guard let days = calendar.dateComponents([.day], from: anchorWeek, to: currentWeek).day else { return nil }
                let weeks = days / 7
                guard weeks >= 0, weeks % interval == 0 else { return nil }
            case .month:
                guard let day = components.day else { return nil }
                let anchorComponents = calendar.dateComponents([.year, .month], from: anchorDate)
                guard let currentYear = components.year,
                      let currentMonth = components.month,
                      let anchorYear = anchorComponents.year,
                      let anchorMonth = anchorComponents.month else {
                    return nil
                }
                let months = (currentYear - anchorYear) * 12 + (currentMonth - anchorMonth)
                let effectiveDay = effectiveDayOfMonth(for: date, calendar: calendar)
                guard months >= 0, months % interval == 0, day == effectiveDay else { return nil }
            }
        }

        return String(format: "%04d-%02d-%02d %02d:%02d",
                      components.year ?? 0,
                      components.month ?? 0,
                      components.day ?? 0,
                      hour,
                      minute)
    }

    var summary: String {
        summary(language: L10n.currentLanguage)
    }

    func summary(language: AppLanguage) -> String {
        if !isEnabled || kind == .manual {
            return L10n.text(.automationDisabled, language: language)
        }

        let timeText = times.sorted().map(\.formatted).joined(separator: ", ")
        let rhythmText: String
        switch kind {
        case .manual:
            rhythmText = L10n.text(.manualOnly, language: language)
        case .daily:
            rhythmText = L10n.text(.everyDayAtFormat, language: language, timeText)
        case .weekly, .customWeekdays:
            rhythmText = L10n.text(.everyWeekAtFormat, language: language, weekdaySummary(language: language), timeText)
        case .monthly:
            rhythmText = L10n.text(.everyMonthDayAtFormat, language: language, dayOfMonth, timeText)
        case .everyNDays:
            let interval = max(intervalDays, 1)
            switch intervalUnit {
            case .day:
                rhythmText = interval == 1 ? L10n.text(.everyDayAtFormat, language: language, timeText) : L10n.text(.everyNDaysAtFormat, language: language, interval, timeText)
            case .week:
                rhythmText = interval == 1 ? L10n.text(.everyWeekAtFormat, language: language, weekdaySummary(language: language), timeText) : L10n.text(.everyNWeeksAtFormat, language: language, interval, weekdaySummary(language: language), timeText)
            case .month:
                rhythmText = interval == 1 ? L10n.text(.everyMonthDayAtFormat, language: language, dayOfMonth, timeText) : L10n.text(.everyNMonthsDayAtFormat, language: language, interval, dayOfMonth, timeText)
            }
        }

        return L10n.text(.scheduleSummaryWithModeFormat, language: language, runMode.label(language: language), rhythmText)
    }

    var weekdaySummary: String {
        weekdaySummary(language: L10n.currentLanguage)
    }

    func weekdaySummary(language: AppLanguage) -> String {
        let labels = weekdays.sorted { weekdayOrder($0) < weekdayOrder($1) }.map { Self.shortWeekdayName($0, language: language) }
        return labels.isEmpty ? L10n.text(.noDay, language: language) : labels.joined(separator: ", ")
    }

    func effectiveDayOfMonth(for date: Date, calendar: Calendar = .current) -> Int {
        let range = calendar.range(of: .day, in: .month, for: date)
        let lastDay = range?.upperBound.advanced(by: -1) ?? dayOfMonth
        return min(dayOfMonth, lastDay)
    }

    static func shortWeekdayName(_ weekday: Int) -> String {
        shortWeekdayName(weekday, language: L10n.currentLanguage)
    }

    static func shortWeekdayName(_ weekday: Int, language: AppLanguage) -> String {
        switch weekday {
        case 1: L10n.text(.weekdaySundayShort, language: language)
        case 2: L10n.text(.weekdayMondayShort, language: language)
        case 3: L10n.text(.weekdayTuesdayShort, language: language)
        case 4: L10n.text(.weekdayWednesdayShort, language: language)
        case 5: L10n.text(.weekdayThursdayShort, language: language)
        case 6: L10n.text(.weekdayFridayShort, language: language)
        case 7: L10n.text(.weekdaySaturdayShort, language: language)
        default: ""
        }
    }

    private func weekdayOrder(_ weekday: Int) -> Int {
        weekday == 1 ? 7 : weekday - 1
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case runMode
        case kind
        case times
        case weekdays
        case dayOfMonth
        case intervalDays
        case intervalUnit
        case anchorDate
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        runMode = try container.decodeIfPresent(SyncRunMode.self, forKey: .runMode) ?? .synchronize
        kind = try container.decodeIfPresent(ScheduleKind.self, forKey: .kind) ?? .manual
        times = try container.decodeIfPresent([ClockTime].self, forKey: .times) ?? [ClockTime(hour: 9, minute: 0)]
        weekdays = try container.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? [2]
        dayOfMonth = try container.decodeIfPresent(Int.self, forKey: .dayOfMonth) ?? 1
        intervalDays = try container.decodeIfPresent(Int.self, forKey: .intervalDays) ?? 2
        intervalUnit = try container.decodeIfPresent(ScheduleIntervalUnit.self, forKey: .intervalUnit) ?? .day
        anchorDate = try container.decodeIfPresent(Date.self, forKey: .anchorDate) ?? Date()

        if kind == .customWeekdays {
            kind = .weekly
        }
        if isEnabled && kind == .manual {
            kind = .daily
        }
        if times.isEmpty {
            times = [ClockTime(hour: 9, minute: 0)]
        }
        if weekdays.isEmpty {
            weekdays = [2]
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(runMode, forKey: .runMode)
        try container.encode(kind, forKey: .kind)
        try container.encode(times, forKey: .times)
        try container.encode(weekdays, forKey: .weekdays)
        try container.encode(dayOfMonth, forKey: .dayOfMonth)
        try container.encode(intervalDays, forKey: .intervalDays)
        try container.encode(intervalUnit, forKey: .intervalUnit)
        try container.encode(anchorDate, forKey: .anchorDate)
    }
}

struct SyncJob: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var name: String = L10n.text(.newBackup)
    var sourceKind: SyncSourceKind = .folder
    var sourcePath: String = ""
    var destinations: [SyncDestination] = []
    var exclusions: [SyncExclusion] = []
    var schedule: SyncSchedule = SyncSchedule()
    var isEnabled: Bool = true
    var createdAt: Date = Date()
    var lastRunDate: Date?
    var lastRunSucceeded: Bool?
    var lastRunMessage: String?
    var lastScheduledRunKey: String?
    var history: [SyncHistoryEntry] = []

    init() {}

    var canRun: Bool {
        !sourcePath.isEmpty && destinations.contains(where: \.isEnabled)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case sourceKind
        case sourcePath
        case destinations
        case exclusions
        case schedule
        case isEnabled
        case createdAt
        case lastRunDate
        case lastRunSucceeded
        case lastRunMessage
        case lastScheduledRunKey
        case history
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? L10n.text(.newBackup)
        sourceKind = try container.decodeIfPresent(SyncSourceKind.self, forKey: .sourceKind) ?? .folder
        sourcePath = try container.decodeIfPresent(String.self, forKey: .sourcePath) ?? ""
        destinations = try container.decodeIfPresent([SyncDestination].self, forKey: .destinations) ?? []
        exclusions = try container.decodeIfPresent([SyncExclusion].self, forKey: .exclusions) ?? []
        schedule = try container.decodeIfPresent(SyncSchedule.self, forKey: .schedule) ?? SyncSchedule()
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        lastRunDate = try container.decodeIfPresent(Date.self, forKey: .lastRunDate)
        lastRunSucceeded = try container.decodeIfPresent(Bool.self, forKey: .lastRunSucceeded)
        lastRunMessage = try container.decodeIfPresent(String.self, forKey: .lastRunMessage)
        lastScheduledRunKey = try container.decodeIfPresent(String.self, forKey: .lastScheduledRunKey)
        history = try container.decodeIfPresent([SyncHistoryEntry].self, forKey: .history) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(sourceKind, forKey: .sourceKind)
        try container.encode(sourcePath, forKey: .sourcePath)
        try container.encode(destinations, forKey: .destinations)
        try container.encode(exclusions, forKey: .exclusions)
        try container.encode(schedule, forKey: .schedule)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(lastRunDate, forKey: .lastRunDate)
        try container.encodeIfPresent(lastRunSucceeded, forKey: .lastRunSucceeded)
        try container.encodeIfPresent(lastRunMessage, forKey: .lastRunMessage)
        try container.encodeIfPresent(lastScheduledRunKey, forKey: .lastScheduledRunKey)
        try container.encode(history, forKey: .history)
    }
}

struct SyncHistoryEntry: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var date: Date
    var succeeded: Bool
    var message: String
}

struct AppSettings: Codable, Equatable {
    var launchAtLogin: Bool = false
    var lastLaunchAtLoginError: String?
    var languageCode: String?
}

struct DataSnapshot: Codable {
    var jobs: [SyncJob]
    var settings: AppSettings
}

enum SyncLogLevel: String, Codable {
    case info
    case success
    case warning
    case error
}

struct SyncLogEntry: Identifiable, Codable {
    var id: UUID = UUID()
    var date: Date = Date()
    var jobID: UUID?
    var jobName: String?
    var level: SyncLogLevel
    var message: String
}

struct SyncReport {
    var imported: Int = 0
    var copied: Int = 0
    var updated: Int = 0
    var deleted: Int = 0
    var conflicts: Int = 0

    var summary: String {
        L10n.text(.syncReportSummaryFormat, imported, copied, updated, deleted, conflicts)
    }
}
