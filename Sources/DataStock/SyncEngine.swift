import Foundation

enum SyncEngineError: LocalizedError {
    case missingSource(String)
    case invalidSource(String)
    case invalidDestination(String)
    case overlappingPaths(String)

    var errorDescription: String? {
        switch self {
        case .missingSource(let path):
            return L10n.text(.missingSourceFormat, path)
        case .invalidSource(let path):
            return L10n.text(.invalidSourceFormat, path)
        case .invalidDestination(let path):
            return L10n.text(.invalidDestinationFormat, path)
        case .overlappingPaths(let path):
            return L10n.text(.sourceOverlapsDestinationFormat, path)
        }
    }
}

final class SyncEngine {
    private let fileManager = FileManager.default
    private let fileKeys: Set<URLResourceKey> = [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey]

    func synchronize(job: SyncJob, mode: SyncRunMode = .synchronize, progress: (SyncLogEntry) -> Void) throws -> SyncReport {
        var report = SyncReport()
        progress(SyncLogEntry(jobID: job.id, jobName: job.name, level: .info, message: L10n.text(mode == .transfer ? .transferStarted : .syncStarted)))

        switch job.sourceKind {
        case .folder:
            try synchronizeFolder(job: job, mode: mode, report: &report, progress: progress)
        case .file:
            try synchronizeFile(job: job, mode: mode, report: &report, progress: progress)
        }

        let finishedKey: L10n.Key = mode == .transfer ? .transferFinishedFormat : .syncFinishedFormat
        progress(SyncLogEntry(jobID: job.id, jobName: job.name, level: .success, message: L10n.text(finishedKey, report.summary)))
        return report
    }

    private func synchronizeFolder(job: SyncJob, mode: SyncRunMode, report: inout SyncReport, progress: (SyncLogEntry) -> Void) throws {
        let source = URL(fileURLWithPath: job.sourcePath).standardizedFileURL
        var sourceIsDirectory = ObjCBool(false)
        guard fileManager.fileExists(atPath: source.path, isDirectory: &sourceIsDirectory) else {
            throw SyncEngineError.missingSource(source.path)
        }
        guard sourceIsDirectory.boolValue else {
            throw SyncEngineError.invalidSource(source.path)
        }

        let destinations = job.destinations.filter(\.isEnabled).map { URL(fileURLWithPath: $0.path).standardizedFileURL }
        let exclusions = ExclusionMatcher(exclusions: job.exclusions)
        try validateNoOverlap(source: source, destinations: destinations)

        if mode == .synchronize {
            for destination in destinations {
                try ensureDirectory(destination)
                progress(SyncLogEntry(jobID: job.id, jobName: job.name, level: .info, message: L10n.text(.importNewItemsFormat, destination.path)))
                try importMissingItems(from: destination, to: source, exclusions: exclusions, report: &report)
            }
        }

        for destination in destinations {
            progress(SyncLogEntry(jobID: job.id, jobName: job.name, level: .info, message: L10n.text(.replaceChildDirectoryFormat, destination.path)))
            try mirrorDirectory(from: source, to: destination, exclusions: exclusions, report: &report)
        }
    }

    private func synchronizeFile(job: SyncJob, mode: SyncRunMode, report: inout SyncReport, progress: (SyncLogEntry) -> Void) throws {
        let source = URL(fileURLWithPath: job.sourcePath).standardizedFileURL
        var sourceIsDirectory = ObjCBool(false)
        guard fileManager.fileExists(atPath: source.path, isDirectory: &sourceIsDirectory) else {
            throw SyncEngineError.missingSource(source.path)
        }
        guard !sourceIsDirectory.boolValue else {
            throw SyncEngineError.invalidSource(source.path)
        }

        let destinations = job.destinations.filter(\.isEnabled).map { URL(fileURLWithPath: $0.path).standardizedFileURL }
        try validateNoOverlap(source: source.deletingLastPathComponent(), destinations: destinations)

        if mode == .synchronize {
            for destinationFolder in destinations {
                try ensureDirectory(destinationFolder)
                let childFile = destinationFolder.appendingPathComponent(source.lastPathComponent)
                if fileManager.fileExists(atPath: childFile.path), try filesDiffer(source, childFile) {
                    if try isNewer(childFile, than: source) {
                        let backup = try uniqueConflictURL(for: source)
                        try fileManager.copyItem(at: source, to: backup)
                        try fileManager.removeItem(at: source)
                        try fileManager.copyItem(at: childFile, to: source)
                        report.imported += 1
                        report.conflicts += 1
                        progress(SyncLogEntry(jobID: job.id, jobName: job.name, level: .warning, message: L10n.text(.childNewerImportedFormat, backup.lastPathComponent)))
                    }
                }
            }
        }

        for destinationFolder in destinations {
            let childFile = destinationFolder.appendingPathComponent(source.lastPathComponent)
            if fileManager.fileExists(atPath: childFile.path) {
                if try filesDiffer(source, childFile) {
                    try fileManager.removeItem(at: childFile)
                    try fileManager.copyItem(at: source, to: childFile)
                    report.updated += 1
                }
            } else {
                try fileManager.copyItem(at: source, to: childFile)
                report.copied += 1
            }
        }
    }

    private func importMissingItems(from child: URL, to parent: URL, exclusions: ExclusionMatcher, report: inout SyncReport) throws {
        guard let enumerator = fileManager.enumerator(
            at: child,
            includingPropertiesForKeys: Array(fileKeys),
            options: []
        ) else { return }

        for case let item as URL in enumerator {
            let relative = relativePath(from: child, to: item)
            guard !relative.isEmpty else { continue }

            let values = try item.resourceValues(forKeys: fileKeys)
            if exclusions.contains(relative) {
                if values.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            let target = parent.appendingPathComponent(relative)
            if values.isDirectory == true {
                if !fileManager.fileExists(atPath: target.path) {
                    try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                }
                continue
            }

            try ensureDirectory(target.deletingLastPathComponent())
            if !fileManager.fileExists(atPath: target.path) {
                try fileManager.copyItem(at: item, to: target)
                report.imported += 1
            } else if try filesDiffer(item, target), try isNewer(item, than: target) {
                let conflict = try uniqueConflictURL(for: target)
                try fileManager.copyItem(at: item, to: conflict)
                report.imported += 1
                report.conflicts += 1
            }
        }
    }

    private func mirrorDirectory(from source: URL, to destination: URL, exclusions: ExclusionMatcher, report: inout SyncReport) throws {
        try ensureDirectory(destination)

        var sourceRelativePaths = Set<String>()
        guard let sourceEnumerator = fileManager.enumerator(
            at: source,
            includingPropertiesForKeys: Array(fileKeys),
            options: []
        ) else { return }

        for case let sourceItem as URL in sourceEnumerator {
            let relative = relativePath(from: source, to: sourceItem)
            guard !relative.isEmpty else { continue }

            let values = try sourceItem.resourceValues(forKeys: fileKeys)
            if exclusions.contains(relative) {
                if values.isDirectory == true {
                    sourceEnumerator.skipDescendants()
                }
                continue
            }

            sourceRelativePaths.insert(relative)
            let target = destination.appendingPathComponent(relative)
            if values.isDirectory == true {
                try ensureDirectory(target)
            } else {
                try ensureDirectory(target.deletingLastPathComponent())
                var targetIsDirectory = ObjCBool(false)
                if fileManager.fileExists(atPath: target.path, isDirectory: &targetIsDirectory) {
                    let shouldReplace: Bool
                    if targetIsDirectory.boolValue {
                        shouldReplace = true
                    } else {
                        shouldReplace = try filesDiffer(sourceItem, target)
                    }
                    if shouldReplace {
                        try fileManager.removeItem(at: target)
                        try fileManager.copyItem(at: sourceItem, to: target)
                        report.updated += 1
                    }
                } else {
                    try fileManager.copyItem(at: sourceItem, to: target)
                    report.copied += 1
                }
            }
        }

        guard let destinationEnumerator = fileManager.enumerator(
            at: destination,
            includingPropertiesForKeys: Array(fileKeys),
            options: []
        ) else { return }

        let extras = destinationEnumerator.compactMap { item -> URL? in
            guard let url = item as? URL else { return nil }
            let relative = relativePath(from: destination, to: url)
            return sourceRelativePaths.contains(relative) ? nil : url
        }
        .sorted { $0.path.count > $1.path.count }

        for extra in extras {
            try fileManager.removeItem(at: extra)
            report.deleted += 1
        }
    }

    private func validateNoOverlap(source: URL, destinations: [URL]) throws {
        let sourcePath = canonicalPath(source)
        for destination in destinations {
            var isDirectory = ObjCBool(false)
            if fileManager.fileExists(atPath: destination.path, isDirectory: &isDirectory), !isDirectory.boolValue {
                throw SyncEngineError.invalidDestination(destination.path)
            }

            let destinationPath = canonicalPath(destination)
            if sourcePath == destinationPath ||
                sourcePath.hasPrefix(destinationPath + "/") ||
                destinationPath.hasPrefix(sourcePath + "/") {
                throw SyncEngineError.overlappingPaths(destination.path)
            }
        }
    }

    private func ensureDirectory(_ url: URL) throws {
        var isDirectory = ObjCBool(false)
        if fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            if !isDirectory.boolValue {
                throw SyncEngineError.invalidDestination(url.path)
            }
            return
        }
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private func filesDiffer(_ lhs: URL, _ rhs: URL) throws -> Bool {
        let left = try lhs.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let right = try rhs.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        if left.fileSize != right.fileSize { return true }
        let delta = abs((left.contentModificationDate ?? .distantPast).timeIntervalSince(right.contentModificationDate ?? .distantPast))
        return delta > 1
    }

    private func isNewer(_ lhs: URL, than rhs: URL) throws -> Bool {
        let left = try lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
        let right = try rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
        return left.timeIntervalSince(right) > 1
    }

    private func uniqueConflictURL(for original: URL) throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let directory = original.deletingLastPathComponent()
        let base = original.deletingPathExtension().lastPathComponent
        let pathExtension = original.pathExtension
        var candidate = conflictURL(directory: directory, base: base, stamp: stamp, index: nil, pathExtension: pathExtension)
        var index = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = conflictURL(directory: directory, base: base, stamp: stamp, index: index, pathExtension: pathExtension)
            index += 1
        }
        return candidate
    }

    private func conflictURL(directory: URL, base: String, stamp: String, index: Int?, pathExtension: String) -> URL {
        let suffix = index.map { "-\($0)" } ?? ""
        var url = directory.appendingPathComponent("\(base).conflit-\(stamp)\(suffix)")
        if !pathExtension.isEmpty {
            url.appendPathExtension(pathExtension)
        }
        return url
    }

    private func relativePath(from root: URL, to item: URL) -> String {
        let rootPath = canonicalPath(root)
        let itemPath = canonicalPath(item)
        guard itemPath.hasPrefix(rootPath) else { return "" }
        let start = itemPath.index(itemPath.startIndex, offsetBy: rootPath.count)
        return String(itemPath[start...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func canonicalPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}

private struct ExclusionMatcher {
    private let relativePaths: [String]

    init(exclusions: [SyncExclusion]) {
        relativePaths = exclusions
            .map { Self.normalized($0.relativePath) }
            .filter { !$0.isEmpty }
    }

    func contains(_ relativePath: String) -> Bool {
        let normalizedPath = Self.normalized(relativePath)
        guard !normalizedPath.isEmpty else { return false }

        return relativePaths.contains { excludedPath in
            normalizedPath == excludedPath || normalizedPath.hasPrefix(excludedPath + "/")
        }
    }

    private static func normalized(_ path: String) -> String {
        path
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .joined(separator: "/")
    }
}
