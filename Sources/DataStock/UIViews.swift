import AppKit
import SwiftUI

struct DataStockRootView: View {
    @ObservedObject var store: DataStore
    @ObservedObject var chromeState: WindowChromeState
    @State private var selectedJobID: UUID?

    var body: some View {
        ZStack {
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
                .ignoresSafeArea()

            NavigationSplitView(columnVisibility: $chromeState.columnVisibility) {
                SidebarView(store: store, selectedJobID: $selectedJobID)
                    .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 420)
            } detail: {
                detailContent
            }
        }
        .tint(.blue)
        .removeNativeSidebarToggleIfAvailable()
        .onAppear {
            if selectedJobID == nil {
                selectedJobID = store.jobs.first?.id
            }
        }
        .onChange(of: store.jobs) { jobs in
            if let selectedJobID, jobs.contains(where: { $0.id == selectedJobID }) {
                return
            }
            selectedJobID = jobs.first?.id
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if let binding = selectedJobBinding {
            JobDetailView(job: binding, store: store)
        } else {
            EmptyStateView(language: store.language) {
                selectedJobID = store.addJob()
            }
        }
    }

    private var selectedJobBinding: Binding<SyncJob>? {
        guard let selectedJobID,
              store.jobs.contains(where: { $0.id == selectedJobID }) else {
            return nil
        }

        return Binding {
            store.jobs.first(where: { $0.id == selectedJobID }) ?? SyncJob()
        } set: { updatedJob in
            guard let index = store.jobs.firstIndex(where: { $0.id == selectedJobID }) else { return }
            store.jobs[index] = updatedJob
            store.save()
        }
    }
}

private extension View {
    @ViewBuilder
    func removeNativeSidebarToggleIfAvailable() -> some View {
        if #available(macOS 14.0, *) {
            self.toolbar(removing: .sidebarToggle)
        } else {
            self
        }
    }
}

struct TitleBarAccessoryView: View {
    @ObservedObject var chromeState: WindowChromeState
    @ObservedObject var store: DataStore

    var body: some View {
        HStack(spacing: 9) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    chromeState.toggleSidebar()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(chromeState.isSidebarVisible ? store.t(.hideParentFolders) : store.t(.showParentFolders))

            Text("DataStock")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer()
        }
        .frame(width: 220, height: 28, alignment: .leading)
    }
}

private struct SidebarView: View {
    @ObservedObject var store: DataStore
    @Binding var selectedJobID: UUID?
    @State private var draggedJobID: UUID?
    @State private var rowFrames: [UUID: CGRect] = [:]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(store.t(.parentFolders))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 6)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.jobs) { job in
                        JobRow(job: job, isRunning: store.runningJobIDs.contains(job.id), language: store.language)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .background(selectionBackground(for: job))
                            .background(JobRowFrameReader(id: job.id))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedJobID = job.id
                            }
                            .gesture(reorderGesture(for: job.id))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.86), value: store.jobs.map(\.id))
            }
            .coordinateSpace(name: "sidebarJobList")
            .onPreferenceChange(JobRowFramePreferenceKey.self) { frames in
                rowFrames = frames
            }

            Divider()

            VStack(spacing: 10) {
                HStack {
                    Button {
                        selectedJobID = store.addJob()
                    } label: {
                        Label(store.t(.add), systemImage: "plus")
                    }

                    Button {
                        if let selectedJobID {
                            store.deleteJob(id: selectedJobID)
                        }
                    } label: {
                        Label(store.t(.delete), systemImage: "trash")
                    }
                    .disabled(selectedJobID == nil)
                }

                SettingsBox(store: store)
            }
            .padding(14)
        }
    }

    private func reorderGesture(for jobID: UUID) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("sidebarJobList"))
            .onChanged { value in
                if draggedJobID == nil {
                    draggedJobID = jobID
                    selectedJobID = jobID
                }
                moveDraggedJob(toY: value.location.y)
            }
            .onEnded { _ in
                if draggedJobID != nil {
                    store.save()
                }
                draggedJobID = nil
            }
    }

    private func moveDraggedJob(toY yPosition: CGFloat) {
        guard let draggedJobID,
              let currentIndex = store.jobs.firstIndex(where: { $0.id == draggedJobID }) else {
            return
        }

        let orderedFrames = store.jobs.compactMap { job -> (id: UUID, frame: CGRect)? in
            guard let frame = rowFrames[job.id] else { return nil }
            return (job.id, frame)
        }
        .sorted { $0.frame.minY < $1.frame.minY }

        guard let lastFrame = orderedFrames.last else { return }

        let targetID = orderedFrames.first { yPosition < $0.frame.midY }?.id ?? lastFrame.id
        guard let targetIndex = store.jobs.firstIndex(where: { $0.id == targetID }),
              targetIndex != currentIndex else {
            return
        }

        withAnimation(.easeInOut(duration: 0.12)) {
            store.moveJob(id: draggedJobID, toIndex: targetIndex, saveImmediately: false)
        }
    }

    private func selectionBackground(for job: SyncJob) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(selectedJobID == job.id ? Color.accentColor.opacity(0.18) : Color.clear)
    }
}

private struct JobRowFrameReader: View {
    var id: UUID

    var body: some View {
        GeometryReader { proxy in
            Color.clear.preference(
                key: JobRowFramePreferenceKey.self,
                value: [id: proxy.frame(in: .named("sidebarJobList"))]
            )
        }
    }
}

private struct JobRowFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct JobRow: View {
    var job: SyncJob
    var isRunning: Bool
    var language: AppLanguage

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: job.sourceKind == .folder ? "folder" : "doc")
                .foregroundStyle(.blue)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(job.name.isEmpty ? L10n.text(.unnamed, language: language) : job.name)
                    .lineLimit(1)
                Text(isRunning ? L10n.text(.running, language: language) : job.schedule.summary(language: language))
                    .font(.caption)
                    .foregroundStyle(isRunning ? .blue : .secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Image(systemName: job.canRun ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(job.canRun ? .green : .orange)
                .help(job.canRun ? L10n.text(.configurationComplete, language: language) : L10n.text(.configurationIncomplete, language: language))
        }
        .padding(.vertical, 4)
    }
}

private struct EmptyStateView: View {
    var language: AppLanguage
    var addAction: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            AppIconView(size: 92)
            Text(L10n.text(.noBackup, language: language))
                .font(.title2.weight(.semibold))
            Button {
                addAction()
            } label: {
                Label(L10n.text(.createBackup, language: language), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
    }
}

private struct JobDetailView: View {
    @Binding var job: SyncJob
    @ObservedObject var store: DataStore

    private var isRunning: Bool {
        store.runningJobIDs.contains(job.id)
    }

    private var runningMode: SyncRunMode? {
        store.runningJobModes[job.id]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                sourceSection
                destinationsSection
                automationSection
                statusSection
                logSection
                historySection
            }
            .padding(26)
            .frame(maxWidth: 860, alignment: .leading)
        }
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            AppIconView(size: 54)

            VStack(alignment: .leading, spacing: 8) {
                TextField(store.t(.name), text: $job.name)
                    .font(.title.weight(.semibold))
                    .textFieldStyle(.plain)
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    store.run(jobID: job.id, mode: .synchronize)
                } label: {
                    Label(runningMode == .synchronize ? store.t(.syncing) : store.t(.sync), systemImage: runningMode == .synchronize ? "arrow.triangle.2.circlepath" : "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!job.canRun || isRunning)

                Button {
                    store.run(jobID: job.id, mode: .transfer)
                } label: {
                    Label(runningMode == .transfer ? store.t(.transferring) : store.t(.transfer), systemImage: runningMode == .transfer ? "arrow.triangle.2.circlepath" : "arrowshape.turn.up.right.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!job.canRun || isRunning)
                .help(store.t(.transferHelp))
            }
        }
    }

    private var sourceSection: some View {
        GroupBox(store.t(.parentFolder)) {
            VStack(alignment: .leading, spacing: 12) {
                PathField(
                    title: job.sourceKind == .folder ? store.t(.source) : store.t(.sourceFile),
                    placeholder: store.t(.pathPlaceholder),
                    path: $job.sourcePath,
                    language: store.language
                ) {
                    if let url = choosePath(canChooseFiles: true, canChooseDirectories: true).first {
                        job.sourcePath = url.path
                        if let detectedKind = detectSourceKind(at: url) {
                            job.sourceKind = detectedKind
                        }
                    }
                }
                .onChange(of: job.sourcePath) { path in
                    if let detectedKind = detectSourceKind(at: URL(fileURLWithPath: path)) {
                        job.sourceKind = detectedKind
                    }
                }

                if job.sourceKind == .folder {
                    Divider()
                        .padding(.vertical, 2)

                    exclusionsEditor
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var exclusionsEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.t(.excludedItems))
                .font(.caption)
                .foregroundStyle(.secondary)

            if job.exclusions.isEmpty {
                Text(store.t(.noExcludedItem))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(job.exclusions) { exclusion in
                    HStack(spacing: 10) {
                        Image(systemName: exclusionIconName(for: exclusion))
                            .foregroundStyle(.blue)
                            .frame(width: 18)

                        Text(exclusion.relativePath)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer()

                        Button {
                            editExclusion(exclusion)
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .help(store.t(.edit))

                        Button {
                            removeExclusion(id: exclusion.id)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .help(store.t(.remove))
                    }
                }
            }

            Button {
                addExclusions()
            } label: {
                Label(store.t(.addExclusion), systemImage: "plus")
            }
            .disabled(job.sourcePath.isEmpty)
        }
    }

    private var destinationsSection: some View {
        GroupBox(store.t(.childDirectory)) {
            VStack(alignment: .leading, spacing: 12) {
                if job.destinations.isEmpty {
                    Text(store.t(.noChildDirectory))
                        .foregroundStyle(.secondary)
                }

                ForEach(job.destinations.indices, id: \.self) { index in
                    HStack(spacing: 10) {
                        Toggle("", isOn: $job.destinations[index].isEnabled)
                            .labelsHidden()

                        TextField(store.t(.childDirectoryPlaceholder), text: $job.destinations[index].path)
                            .textFieldStyle(.roundedBorder)

                        Button {
                            if let url = choosePath(canChooseFiles: false, canChooseDirectories: true).first {
                                job.destinations[index].path = url.path
                            }
                        } label: {
                            Image(systemName: "folder")
                        }
                        .help(store.t(.choose))

                        Button {
                            job.destinations.remove(at: index)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .help(store.t(.remove))
                    }
                }

                Button {
                    let urls = choosePath(canChooseFiles: false, canChooseDirectories: true, allowsMultipleSelection: true)
                    for url in urls {
                        job.destinations.append(SyncDestination(path: url.path))
                    }
                } label: {
                    Label(store.t(.addDirectory), systemImage: "plus")
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var automationSection: some View {
        GroupBox(store.t(.automation)) {
            ScheduleEditor(schedule: $job.schedule, language: store.language)
                .padding(.vertical, 4)
        }
    }

    private var statusSection: some View {
        GroupBox(store.t(.status)) {
            VStack(alignment: .leading, spacing: 8) {
                Label(job.canRun ? store.t(.ready) : store.t(.configurationIncomplete), systemImage: job.canRun ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(job.canRun ? .green : .orange)

                if let lastRunDate = job.lastRunDate {
                    HStack {
                        Text(store.t(.lastSync))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(dateText(lastRunDate))
                    }
                }

                if let message = job.lastRunMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(job.lastRunSucceeded == false ? .red : .secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var logSection: some View {
        GroupBox(store.t(.log)) {
            VStack(alignment: .leading, spacing: 8) {
                let visibleLogs = store.logs.filter { $0.jobID == nil || $0.jobID == job.id }.prefix(10)
                if visibleLogs.isEmpty {
                    Text(store.t(.noEvent))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(visibleLogs)) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: iconName(for: entry.level))
                                .foregroundStyle(color(for: entry.level))
                                .frame(width: 18)
                            Text(entry.message)
                                .lineLimit(2)
                            Spacer()
                            Text(timeText(entry.date))
                                .foregroundStyle(.secondary)
                                .font(.caption)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var historySection: some View {
        GroupBox(store.t(.history)) {
            VStack(alignment: .leading, spacing: 8) {
                let entries = visibleHistory
                if entries.isEmpty {
                    Text(store.t(.noSync))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(entries) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: entry.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .foregroundStyle(entry.succeeded ? .green : .red)
                                .frame(width: 18)

                            Text(dateText(entry.date))
                            Spacer()
                            Text(entry.succeeded ? store.t(.success) : store.t(.failure))
                                .foregroundStyle(entry.succeeded ? .green : .red)
                                .font(.caption.weight(.medium))
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var visibleHistory: [SyncHistoryEntry] {
        if !job.history.isEmpty {
            return Array(job.history.prefix(10))
        }

        if let lastRunDate = job.lastRunDate {
            return [
                SyncHistoryEntry(
                    date: lastRunDate,
                    succeeded: job.lastRunSucceeded ?? false,
                    message: job.lastRunMessage ?? ""
                )
            ]
        }

        return []
    }

    private func iconName(for level: SyncLogLevel) -> String {
        switch level {
        case .info: "info.circle"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
    }

    private func color(for level: SyncLogLevel) -> Color {
        switch level {
        case .info: .blue
        case .success: .green
        case .warning: .orange
        case .error: .red
        }
    }

    private func dateText(_ date: Date) -> String {
        Self.dateFormatter(language: store.language).string(from: date)
    }

    private func timeText(_ date: Date) -> String {
        Self.timeFormatter(language: store.language).string(from: date)
    }

    private func addExclusions() {
        let sourceURL = URL(fileURLWithPath: job.sourcePath).standardizedFileURL
        let urls = choosePath(
            canChooseFiles: true,
            canChooseDirectories: true,
            allowsMultipleSelection: true,
            initialDirectory: sourceURL
        )

        var updatedJob = job
        for url in urls {
            guard let relativePath = relativeExclusionPath(for: url, source: sourceURL),
                  !updatedJob.exclusions.contains(where: { $0.relativePath == relativePath }) else {
                continue
            }
            updatedJob.exclusions.append(SyncExclusion(relativePath: relativePath))
        }
        job = updatedJob
    }

    private func editExclusion(_ exclusion: SyncExclusion) {
        let sourceURL = URL(fileURLWithPath: job.sourcePath).standardizedFileURL
        let currentURL = sourceURL.appendingPathComponent(exclusion.relativePath)
        let initialDirectory = FileManager.default.fileExists(atPath: currentURL.path)
            ? currentURL.deletingLastPathComponent()
            : sourceURL

        guard let url = choosePath(
            canChooseFiles: true,
            canChooseDirectories: true,
            initialDirectory: initialDirectory
        ).first,
              let relativePath = relativeExclusionPath(for: url, source: sourceURL) else {
            return
        }

        var updatedJob = job
        guard !updatedJob.exclusions.contains(where: { $0.id != exclusion.id && $0.relativePath == relativePath }),
              let index = updatedJob.exclusions.firstIndex(where: { $0.id == exclusion.id }) else {
            return
        }

        updatedJob.exclusions[index].relativePath = relativePath
        job = updatedJob
    }

    private func removeExclusion(id: UUID) {
        var updatedJob = job
        updatedJob.exclusions.removeAll { $0.id == id }
        job = updatedJob
    }

    private func exclusionIconName(for exclusion: SyncExclusion) -> String {
        let sourceURL = URL(fileURLWithPath: job.sourcePath)
        let url = sourceURL.appendingPathComponent(exclusion.relativePath)
        return detectSourceKind(at: url) == .folder ? "folder" : "doc"
    }

    private static func dateFormatter(language: AppLanguage) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: language.localeIdentifier)
        return formatter
    }

    private static func timeFormatter(language: AppLanguage) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: language.localeIdentifier)
        return formatter
    }
}

private struct PathField: View {
    var title: String
    var placeholder: String
    @Binding var path: String
    var language: AppLanguage
    var chooseAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField(placeholder, text: $path)
                    .textFieldStyle(.roundedBorder)

                Button {
                    chooseAction()
                } label: {
                    Image(systemName: "folder")
                }
                .help(L10n.text(.choose, language: language))
            }
        }
    }
}

private struct ScheduleEditor: View {
    @Binding var schedule: SyncSchedule
    var language: AppLanguage

    private let scheduleChoices: [ScheduleKind] = [.daily, .weekly, .monthly, .everyNDays]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(L10n.text(.automationToggle, language: language), isOn: Binding(
                get: { schedule.isEnabled },
                set: { enabled in
                    schedule.isEnabled = enabled
                    normalizeScheduleKind()
                }
            ))
                .toggleStyle(.switch)

            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.text(.automationMode, language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker(L10n.text(.automationMode, language: language), selection: $schedule.runMode) {
                    ForEach(SyncRunMode.allCases) { mode in
                        Text(mode.label(language: language)).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)
            }
            .disabled(!schedule.isEnabled)

            Picker(L10n.text(.rhythm, language: language), selection: Binding(
                get: { normalizedKind },
                set: { kind in
                    schedule.kind = kind
                    normalizeScheduleKind()
                }
            )) {
                ForEach(scheduleChoices) { kind in
                    Text(kind.label(language: language)).tag(kind)
                }
            }
            .pickerStyle(.menu)
            .disabled(!schedule.isEnabled)

            if schedule.isEnabled {
                timeRows
                scheduleSpecificControls
            }
        }
        .onAppear {
            normalizeScheduleKind()
        }
    }

    private var normalizedKind: ScheduleKind {
        switch schedule.kind {
        case .manual:
            return .daily
        case .customWeekdays:
            return .weekly
        case .daily, .weekly, .monthly, .everyNDays:
            return schedule.kind
        }
    }

    private func normalizeScheduleKind() {
        guard schedule.isEnabled else { return }
        if schedule.kind == .manual {
            schedule.kind = .daily
        } else if schedule.kind == .customWeekdays {
            schedule.kind = .weekly
        }
    }

    private var timeRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text(.hours, language: language))
                .font(.caption)
                .foregroundStyle(.secondary)

            ForEach(schedule.times.indices, id: \.self) { index in
                HStack(spacing: 5) {
                    Picker(L10n.text(.hour, language: language), selection: Binding(
                        get: { schedule.times[index].hour },
                        set: { schedule.times[index].hour = $0; schedule.times.sort() }
                    )) {
                        ForEach(0..<24, id: \.self) { hour in
                            Text(String(format: "%02d", hour)).tag(hour)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 78)

                    Text(L10n.text(.timeSeparator, language: language))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Picker(L10n.text(.minute, language: language), selection: Binding(
                        get: { schedule.times[index].minute },
                        set: { schedule.times[index].minute = $0; schedule.times.sort() }
                    )) {
                        ForEach(Array(stride(from: 0, through: 55, by: 5)), id: \.self) { minute in
                            Text(String(format: "%02d", minute)).tag(minute)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 78)

                    Button {
                        schedule.times.remove(at: index)
                        if schedule.times.isEmpty {
                            schedule.times = [ClockTime(hour: 9, minute: 0)]
                        }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .help(L10n.text(.remove, language: language))
                }
            }

            Button {
                schedule.times.append(ClockTime(hour: 9, minute: 0))
                schedule.times.sort()
            } label: {
                Label(L10n.text(.addTime, language: language), systemImage: "plus")
            }
        }
    }

    @ViewBuilder
    private var scheduleSpecificControls: some View {
        switch schedule.kind {
        case .manual, .daily:
            EmptyView()
        case .weekly, .customWeekdays:
            WeekdayPicker(selectedWeekdays: $schedule.weekdays, language: language)
        case .monthly:
            MonthDayPicker(dayOfMonth: $schedule.dayOfMonth, language: language)
        case .everyNDays:
            intervalControls
        }
    }

    private var intervalControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Stepper(value: $schedule.intervalDays, in: 1...365) {
                    Text(L10n.text(.intervalFormat, language: language, max(schedule.intervalDays, 1)))
                }
                .fixedSize(horizontal: true, vertical: false)

                Picker(L10n.text(.unit, language: language), selection: $schedule.intervalUnit) {
                    ForEach(ScheduleIntervalUnit.allCases) { unit in
                        Text(unit.label(language: language)).tag(unit)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 118)
            }

            switch schedule.intervalUnit {
            case .day:
                EmptyView()
            case .week:
                WeekdayPicker(selectedWeekdays: $schedule.weekdays, language: language)
            case .month:
                MonthDayPicker(dayOfMonth: $schedule.dayOfMonth, language: language)
            }
        }
    }
}

private struct WeekdayPicker: View {
    @Binding var selectedWeekdays: Set<Int>
    var language: AppLanguage

    private var weekdays: [(Int, String)] {
        [
            (2, L10n.text(.weekdayMondayShort, language: language)),
            (3, L10n.text(.weekdayTuesdayShort, language: language)),
            (4, L10n.text(.weekdayWednesdayShort, language: language)),
            (5, L10n.text(.weekdayThursdayShort, language: language)),
            (6, L10n.text(.weekdayFridayShort, language: language)),
            (7, L10n.text(.weekdaySaturdayShort, language: language)),
            (1, L10n.text(.weekdaySundayShort, language: language))
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text(.weekdaysFormat, language: language, selectedSummary))
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                ForEach(weekdays, id: \.0) { weekday, label in
                    Button {
                        if selectedWeekdays.contains(weekday) {
                            selectedWeekdays.remove(weekday)
                        } else {
                            selectedWeekdays.insert(weekday)
                        }
                        if selectedWeekdays.isEmpty {
                            selectedWeekdays.insert(weekday)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: selectedWeekdays.contains(weekday) ? "checkmark.circle.fill" : "circle")
                            Text(label)
                        }
                        .font(.callout)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .frame(minWidth: 64)
                        .foregroundStyle(selectedWeekdays.contains(weekday) ? Color.white : Color.primary)
                        .background {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(selectedWeekdays.contains(weekday) ? Color.blue : Color.clear)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(selectedWeekdays.contains(weekday) ? Color.blue : Color.secondary.opacity(0.35), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var selectedSummary: String {
        let labels = selectedWeekdays
            .sorted { weekdayOrder($0) < weekdayOrder($1) }
            .compactMap { weekday in weekdays.first(where: { $0.0 == weekday })?.1 }
        return labels.isEmpty ? L10n.text(.noDay, language: language) : labels.joined(separator: ", ")
    }

    private func weekdayOrder(_ weekday: Int) -> Int {
        weekday == 1 ? 7 : weekday - 1
    }
}

private struct MonthDayPicker: View {
    @Binding var dayOfMonth: Int
    var language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Stepper(value: $dayOfMonth, in: 1...31) {
                Text(L10n.text(.dayOfMonthFormat, language: language, dayOfMonth))
            }

            Text(L10n.text(.shorterMonthsUseLastDay, language: language))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct SettingsBox: View {
    @ObservedObject var store: DataStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(store.t(.launchAtStartup), isOn: Binding(
                get: { store.settings.launchAtLogin },
                set: { store.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.switch)

            Text(LaunchAtLoginManager.statusText(language: store.language))
                .font(.caption)
                .foregroundStyle(.secondary)

            if let error = store.settings.lastLaunchAtLoginError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            Divider()
                .padding(.vertical, 2)

            Picker(store.t(.language), selection: Binding(
                get: { store.language },
                set: { store.setLanguage($0) }
            )) {
                ForEach(AppLanguage.menuLanguages) { language in
                    Text(language.nativeDisplayName).tag(language)
                }
            }
            .pickerStyle(.menu)

            Divider()
                .padding(.vertical, 2)

            Button {
                (NSApp.delegate as? AppDelegate)?.showStatusItem()
            } label: {
                Label(store.t(.showMenuBarIcon), systemImage: "menubar.rectangle")
            }
            .buttonStyle(.bordered)

            Button(role: .destructive) {
                NSApp.terminate(nil)
            } label: {
                Label(store.t(.appQuit), systemImage: "power")
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AppIconView: View {
    var size: CGFloat

    var body: some View {
        if let image = appIconImage() {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "externaldrive.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(.blue)
                .frame(width: size, height: size)
        }
    }

    private func appIconImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "DataStockIcon", withExtension: "png") {
            return NSImage(contentsOf: url)
        }
        let developmentPath = "/Users/maximejansen/Documents/Codex/Datastock/Resources/DataStockIcon.png"
        return NSImage(contentsOfFile: developmentPath)
    }
}

private func choosePath(
    canChooseFiles: Bool,
    canChooseDirectories: Bool,
    allowsMultipleSelection: Bool = false,
    initialDirectory: URL? = nil
) -> [URL] {
    let panel = NSOpenPanel()
    panel.canChooseFiles = canChooseFiles
    panel.canChooseDirectories = canChooseDirectories
    panel.allowsMultipleSelection = allowsMultipleSelection
    panel.canCreateDirectories = true
    panel.directoryURL = initialDirectory
    return panel.runModal() == .OK ? panel.urls : []
}

private func detectSourceKind(at url: URL) -> SyncSourceKind? {
    var isDirectory = ObjCBool(false)
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
        return nil
    }
    return isDirectory.boolValue ? .folder : .file
}

private func relativeExclusionPath(for url: URL, source: URL) -> String? {
    let sourcePath = canonicalPath(source)
    let itemPath = canonicalPath(url)
    guard itemPath != sourcePath,
          itemPath.hasPrefix(sourcePath + "/") else {
        return nil
    }

    let start = itemPath.index(itemPath.startIndex, offsetBy: sourcePath.count)
    return String(itemPath[start...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
}

private func canonicalPath(_ url: URL) -> String {
    url.resolvingSymlinksInPath().standardizedFileURL.path
}
