import Foundation

enum Demo: String, CaseIterable {
    case camera, films, roll, sheet, editor, batch, stats, paywall

    static func fromArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> Demo? {
        guard let index = arguments.firstIndex(of: "-demo"), arguments.indices.contains(index + 1) else { return nil }
        return Demo(rawValue: arguments[index + 1])
    }
}

struct Access {
    let pro: Bool
    var batchLimit: Int { pro ? 36 : 6 }
    var pdf: Bool { pro }
    func film(_ id: Int) -> Bool { Film.all.indices.contains(id) && (pro || id < 4) }
    func frame(_ id: Int) -> Bool { (0...8).contains(id) && (pro || id <= 2) }
    func batch(_ count: Int) -> Bool { (1...batchLimit).contains(count) }
}

struct Settings: Codable, Equatable {
    var originals = true
    var prints = true
    var sound = true
    var stamp = true
    var format = 0
    var lens = 0
}

struct Shot: Identifiable, Codable {
    var id = UUID()
    var printID = UUID()
    var date = Date()
    var edit = Edit()
    var format = 0

    var original: String { "\(id.uuidString).source" }
    var result: String { "\(printID.uuidString).jpg" }
    var thumb: String { "\(printID.uuidString)-sm.jpg" }
}

struct Roll: Identifiable, Codable {
    var id = UUID()
    var filmID = 0
    var capacity = 24
    var date = Date()
    var place = ""
    var note = ""
    var shots: [Shot] = []

    var remaining: Int { capacity - shots.count }
    var film: Film { Film.all[filmID] }
}

struct Library: Codable {
    var current = Roll()
    var history: [Roll] = []
    var settings = Settings()

    var rolls: [Roll] { [current] + history }
    var used: [Roll] { rolls.filter { !$0.shots.isEmpty } }
    var count: Int { rolls.reduce(0) { $0 + $1.shots.count } }

    var ranking: [(film: Film, count: Int)] {
        var counts: [Int: Int] = [:]
        for roll in used { counts[roll.filmID, default: 0] += roll.shots.count }
        return counts.map { (film: Film.all[$0.key], count: $0.value) }.sorted { lhs, rhs in
            if lhs.count == rhs.count { return lhs.film.id < rhs.film.id }
            return lhs.count > rhs.count
        }
    }

    mutating func develop() -> UUID? {
        guard !current.shots.isEmpty else { return nil }
        let completed = current
        history.insert(completed, at: 0)
        current = Roll(filmID: completed.filmID, capacity: completed.capacity)
        return completed.id
    }

    mutating func append(_ shot: Shot) -> UUID? {
        if current.shots.isEmpty { current.date = shot.date }
        current.shots.append(shot)
        return current.remaining == 0 ? develop() : nil
    }

    mutating func update(_ roll: Roll) {
        if current.id == roll.id { current = roll }
        else if let index = history.firstIndex(where: { $0.id == roll.id }) { history[index] = roll }
    }

    func validated() throws -> Library {
        var ids = Set<UUID>()
        guard (0...2).contains(settings.format), Lens.names.indices.contains(settings.lens),
              [24, 36].contains(current.capacity),
              current.shots.count < current.capacity else { throw DiskError.invalid }
        for roll in rolls {
            guard ids.insert(roll.id).inserted, Film.all.indices.contains(roll.filmID),
                  [24, 36].contains(roll.capacity), roll.shots.count <= roll.capacity,
                  roll.id == current.id || !roll.shots.isEmpty, roll.place.count <= 32, roll.note.count <= 80,
                  abs(roll.date.timeIntervalSince1970) < 1e12 else { throw DiskError.invalid }
            for shot in roll.shots {
                let edit = shot.edit
                guard ids.insert(shot.id).inserted, ids.insert(shot.printID).inserted,
                      abs(shot.date.timeIntervalSince1970) < 1e12, (0...2).contains(shot.format),
                      (0...1).contains(edit.strength), (-2...2).contains(edit.exposure),
                      (0...2).contains(edit.grain), (0...2).contains(edit.leak),
                      (0...8).contains(edit.frame), (0...6).contains(edit.stamp),
                      Lens.names.indices.contains(edit.lens) else { throw DiskError.invalid }
            }
        }
        return self
    }
}
