import ActivityKit

struct DevelopmentAttributes: ActivityAttributes {
    let total: Int

    struct ContentState: Codable, Hashable {
        let completed: Int
    }
}
