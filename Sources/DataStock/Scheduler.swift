import Foundation

final class Scheduler {
    private weak var store: DataStore?
    private var timer: Timer?
    private let calendar = Calendar.current

    init(store: DataStore) {
        self.store = store
    }

    func start() {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.tick()
        }
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard let store else { return }
        let now = Date()
        for job in store.jobs where job.canRun {
            guard let runKey = job.schedule.runKey(at: now, calendar: calendar),
                  job.lastScheduledRunKey != runKey else {
                continue
            }
            store.run(jobID: job.id, mode: job.schedule.runMode, triggeredByScheduleKey: runKey)
        }
    }
}
