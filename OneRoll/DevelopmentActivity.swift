import ActivityKit
import Foundation

@MainActor
final class DevelopmentActivity {
    private let total: Int
    private let started = Date()
    private var lastUpdate = Date.distantPast
    private var requested = false
    private var activity: Activity<DevelopmentAttributes>?

    init(total: Int) { self.total = total }

    static func clearInterruptedBatches() async {
        for old in Activity<DevelopmentAttributes>.activities {
            await old.end(nil, dismissalPolicy: .immediate)
        }
    }

    func report(_ completed: Int) async {
        let now = Date()
        guard total > 1, now.timeIntervalSince(started) >= 2 else { return }
        let state = DevelopmentAttributes.ContentState(completed: completed)
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(180))
        if let activity {
            guard completed == total || now.timeIntervalSince(lastUpdate) >= 1 else { return }
            lastUpdate = now
            await activity.update(content)
        } else if completed < total, !requested {
            requested = true
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            lastUpdate = now
            activity = try? Activity<DevelopmentAttributes>.request(
                attributes: DevelopmentAttributes(total: total), content: content, pushType: nil
            )
        }
    }

    func finish() async {
        await activity?.end(nil, dismissalPolicy: .immediate)
        activity = nil
    }
}
