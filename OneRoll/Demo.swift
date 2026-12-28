import UIKit

enum Sample {
    static var date: Date {
        let calendar = Calendar(identifier: .gregorian)
        return calendar.date(from: DateComponents(year: 2026, month: 10, day: 18, hour: 16, minute: 42))!
    }

    static func seed(_ disk: PhotoDisk) throws -> Library {
        let fm = FileManager.default
        if fm.fileExists(atPath: disk.root.path) { try fm.removeItem(at: disk.root) }
        try fm.createDirectory(at: disk.root, withIntermediateDirectories: true)
        let names = [String(localized: "镰仓 · 七里滨"), String(localized: "函馆湾"),
                     String(localized: "山中湖"), String(localized: "濑户内海")]
        let captions = [String(localized: "等一班去海边的电车"), String(localized: "日落后，海风也变慢了。"),
                        String(localized: "雾散之前"), String(localized: "岛屿之间")]
        var rolls: [Roll] = []
        for (i, count) in [14, 6, 24, 12].enumerated() {
            let start = date.addingTimeInterval(-Double(i * 604800))
            var roll = Roll(filmID: [0, 1, 3, 0][i], capacity: i == 0 ? 36 : 24, date: start,
                            place: names[i], note: captions[i])
            for j in 0..<count {
                try autoreleasepool {
                    var edit = Edit()
                    if i == 0 && j == 0 { edit.frame = 3; edit.strength = 0.88 }
                    let shot = Shot(date: start.addingTimeInterval(Double(j * 61)), edit: edit)
                    let distinct = i < 2 ? 9 : 6
                    if j < distinct {
                        let slot = (j * 5 + (i == 0 ? 2 : i)) % 6
                        let source = try image(slot)
                        guard let data = source.jpegData(compressionQuality: 0.98) else { throw DiskError.unreadable }
                        try disk.process(shot, film: roll.film, source: data)
                    } else {
                        let other = roll.shots[(j - distinct + 2) % distinct]
                        for (from, to) in [(other.original, shot.original), (other.result, shot.result), (other.thumb, shot.thumb)] {
                            try fm.copyItem(at: disk.url(from), to: disk.url(to))
                        }
                    }
                    roll.shots.append(shot)
                }
            }
            rolls.append(roll)
        }
        let library = Library(current: rolls[0], history: Array(rolls.dropFirst()))
        try disk.store(library)
        return library
    }

    static func image(_ index: Int) throws -> UIImage {
        guard let photo = UIImage(named: "sample\(index % 6 + 1)") else { throw DiskError.unreadable }
        return photo
    }
}
