import UIKit
import ImageIO
import Photos

enum DiskError: Error { case invalid, render, unreadable }

struct PhotoDisk {
    let root: URL

    static func local(demo: Bool) -> PhotoDisk {
        let fm = FileManager.default
        let base = demo ? fm.temporaryDirectory : fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return PhotoDisk(root: base.appendingPathComponent(demo ? "OneRoll-Demo" : "OneRoll", isDirectory: true))
    }

    func url(_ name: String) -> URL { root.appendingPathComponent(name) }
    private var index: URL { url("library.json") }
    private var queue: URL { url("Developing") }
    var previous: URL {
        root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent + ".previous", isDirectory: true)
    }

    func load() throws -> Library {
        let fm = FileManager.default
        if !fm.fileExists(atPath: root.path), fm.fileExists(atPath: previous.path) {
            try fm.moveItem(at: previous, to: root)
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: index.path), try fm.contentsOfDirectory(atPath: root.path).isEmpty {
            try store(Library())
        }
        return try JSONDecoder().decode(Library.self, from: Data(contentsOf: index)).validated()
    }

    func store(_ library: Library) throws {
        try JSONEncoder().encode(library).write(to: index, options: .atomic)
    }

    func expose(_ data: Data, shot: Shot, on roll: Roll) throws {
        var ticket = roll
        ticket.shots = [shot]
        let fm = FileManager.default
        try fm.createDirectory(at: queue, withIntermediateDirectories: true)
        let file = queue.appendingPathComponent(shot.id.uuidString)
        try JSONEncoder().encode(ticket).write(to: file, options: .atomic)
        do { try data.write(to: url(shot.original), options: .atomic) }
        catch {
            finish(shot)
            throw error
        }
    }

    func finish(_ shot: Shot) {
        try? FileManager.default.removeItem(at: queue.appendingPathComponent(shot.id.uuidString))
    }

    func recover(_ existing: Library) -> (library: Library, shots: [Shot]) {
        var library = existing
        var restored: [Shot] = []
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: queue, includingPropertiesForKeys: nil)) ?? []
        let records: [Roll] = files.compactMap { file -> Roll? in
            guard let data = try? Data(contentsOf: file),
                  let ticket = try? JSONDecoder().decode(Roll.self, from: data),
                  ticket.shots.count == 1, ticket.shots[0].id.uuidString == file.lastPathComponent,
                  (try? Library(current: ticket).validated()) != nil else { return nil }
            return ticket
        }.sorted { $0.shots[0].date < $1.shots[0].date }
        for ticket in records {
            let shot = ticket.shots[0]
            if library.rolls.contains(where: { $0.shots.contains(where: { $0.id == shot.id }) })
                || !fm.fileExists(atPath: url(shot.original).path) {
                finish(shot)
                continue
            }
            do {
                try process(shot, film: ticket.film)
                var copy = library
                if copy.current.id == ticket.id && copy.current.filmID == ticket.filmID {
                    _ = copy.append(shot)
                } else if let i = copy.history.firstIndex(where: { $0.id == ticket.id && $0.remaining > 0 }) {
                    copy.history[i].shots.append(shot)
                } else {
                    var saved = ticket
                    saved.id = UUID()
                    saved.date = shot.date
                    copy.history.insert(saved, at: 0)
                }
                try store(copy)
                library = copy
                restored.append(shot)
                finish(shot)
            } catch { continue }
        }
        return (library, restored)
    }

    static func decode(_ data: Data, maxSide: Int) throws -> UIImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw DiskError.unreadable }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw DiskError.unreadable
        }
        return UIImage(cgImage: cg)
    }

    static func taken(_ data: Data) -> Date? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let exif = info[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return df.date(from: text)
    }

    func image(_ file: String, maxSide: Int) throws -> UIImage {
        try Self.decode(Data(contentsOf: url(file), options: .mappedIfSafe), maxSide: maxSide)
    }

    func process(_ shot: Shot, film: Film, source: Data? = nil) throws {
        if let source { try source.write(to: url(shot.original), options: .atomic) }
        do {
            try autoreleasepool {
                let input = try image(shot.original, maxSide: 3840)
                guard let result = FilmEngine.render(input, film: film, edit: shot.edit, date: shot.date, format: shot.format),
                      let data = result.jpegData(compressionQuality: 0.95) else { throw DiskError.render }
                try data.write(to: url(shot.result), options: .atomic)
                try makeThumb(data, shot: shot)
            }
        } catch {
            remove(shot, original: source != nil)
            throw error
        }
    }

    func makeThumb(_ data: Data, shot: Shot) throws {
        guard let thumb = try Self.decode(data, maxSide: 480).jpegData(compressionQuality: 0.86) else { throw DiskError.render }
        try thumb.write(to: url(shot.thumb), options: .atomic)
    }

    func remove(_ shot: Shot, original: Bool) {
        for file in [shot.result, shot.thumb] + (original ? [shot.original] : []) {
            try? FileManager.default.removeItem(at: url(file))
        }
    }

    func sheet(_ roll: Roll) throws -> UIImage {
        let side: Int
        switch roll.shots.count {
        case 1: side = 3000
        case 2...4: side = 1500
        case 5...12: side = 1000
        default: side = 720
        }
        let images: [UIImage] = try roll.shots.map { shot in
            try autoreleasepool { try image(shot.result, maxSide: side) }
        }
        return ContactSheet.image(roll: roll, photos: images)
    }

    func syncWidget(_ library: Library) {
        let active = library.current
        let memories = library.used.flatMap(\.shots).shuffled().prefix(12).map { url($0.thumb) }
        WidgetSnapshot.write(remaining: active.remaining, capacity: active.capacity,
                             filmID: active.filmID, memories: memories)
    }
}

enum PhotoAlbum {
    static func save(_ photos: [Data]) async -> Bool {
        guard !photos.isEmpty else { return true }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for photo in photos {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: photo, options: nil)
                }
            }
            return true
        } catch { return false }
    }

    static func save(_ shots: [Shot], disk: PhotoDisk, settings: Settings) async -> Bool {
        guard settings.originals || settings.prints else { return true }
        for shot in shots {
            do {
                var photos = [Data]()
                if settings.originals { photos.append(try Data(contentsOf: disk.url(shot.original), options: .mappedIfSafe)) }
                if settings.prints { photos.append(try Data(contentsOf: disk.url(shot.result), options: .mappedIfSafe)) }
                guard await save(photos) else { return false }
            } catch { return false }
        }
        return true
    }
}
