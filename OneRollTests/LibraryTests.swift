import UIKit
import XCTest
@testable import OneRoll

final class LibraryTests: XCTestCase {
    func testFreeAndUnlockedLimits() {
        let free = Access(pro: false)
        let unlocked = Access(pro: true)
        XCTAssertEqual(free.batchLimit, 6)
        XCTAssertEqual(unlocked.batchLimit, 36)
        XCTAssertFalse(free.pdf)
        XCTAssertTrue(unlocked.pdf)
        for id in -1...Film.all.count {
            XCTAssertEqual(free.film(id), (0..<4).contains(id))
            XCTAssertEqual(unlocked.film(id), Film.all.indices.contains(id))
        }
        for id in -1...9 {
            XCTAssertEqual(free.frame(id), (0...2).contains(id))
            XCTAssertEqual(unlocked.frame(id), Edit.frameNames.indices.contains(id))
        }
        for count in -1...37 {
            XCTAssertEqual(free.batch(count), (1...6).contains(count))
            XCTAssertEqual(unlocked.batch(count), (1...36).contains(count))
        }
    }

    func testDemoArguments() {
        let expected = ["camera", "films", "roll", "sheet", "editor", "batch", "stats", "paywall"]
        XCTAssertEqual(Set(Demo.allCases.map(\.rawValue)), Set(expected))
        for name in expected {
            XCTAssertEqual(Demo.fromArguments(["OneRoll", "-demo", name, "-other"])?.rawValue, name)
        }
        XCTAssertNil(Demo.fromArguments([]))
        XCTAssertNil(Demo.fromArguments(["OneRoll", "-demo"]))
        XCTAssertNil(Demo.fromArguments(["OneRoll", "-demo", "unknown"]))
        XCTAssertNil(Demo.fromArguments(["OneRoll", "camera"]))
    }

    func testLastFrameDevelopsExactlyOnceAndKeepsStock() throws {
        for capacity in [24, 36] {
            var library = Library(current: Roll(filmID: 2, capacity: capacity, place: "Port", note: "Morning"))
            let id = library.current.id
            XCTAssertNil(library.develop())
            XCTAssertEqual(library.current.id, id)
            let first = Shot(date: Date(timeIntervalSince1970: 1_720_000_000))
            XCTAssertNil(library.append(first))
            for _ in 1..<(capacity - 1) { XCTAssertNil(library.append(Shot())) }
            XCTAssertTrue(library.history.isEmpty)
            XCTAssertEqual(library.current.remaining, 1)
            let last = Shot()
            XCTAssertEqual(library.append(last), id)
            let finished = try XCTUnwrap(library.history.first)
            XCTAssertEqual(finished.date, first.date)
            XCTAssertEqual(finished.shots.last?.id, last.id)
            XCTAssertEqual(finished.remaining, 0)
            XCTAssertEqual(finished.place, "Port")
            XCTAssertEqual(finished.note, "Morning")
            XCTAssertNotEqual(library.current.id, id)
            XCTAssertEqual(library.current.remaining, capacity)
            XCTAssertEqual(library.current.filmID, 2)
            XCTAssertTrue(library.current.place.isEmpty && library.current.note.isEmpty)
            XCTAssertNil(library.develop())
            XCTAssertEqual(library.used.count, 1)
            XCTAssertEqual(library.count, capacity)
            XCTAssertNoThrow(try library.validated())
        }
    }

    func testPartialRollSwitchAndRankingAcrossRolls() throws {
        var library = Library()
        XCTAssertTrue(library.used.isEmpty && library.ranking.isEmpty)
        var completed = [UUID]()
        for (id, count) in [(2, 3), (1, 3), (0, 2), (0, 2)] {
            if let archived = library.develop() { completed.append(archived) }
            library.current.filmID = id
            library.current.capacity = id == 0 ? 36 : 24
            for _ in 0..<count { XCTAssertNil(library.append(Shot())) }
        }
        XCTAssertEqual(library.history.map(\.id), Array(completed.reversed()))
        XCTAssertEqual(library.history.map(\.filmID), [0, 1, 2])
        XCTAssertEqual(library.current.remaining, 34)
        XCTAssertEqual(library.count, 10)
        XCTAssertEqual(library.used.count, 4)
        XCTAssertEqual(library.ranking.map { $0.film.id }, [0, 1, 2])
        XCTAssertEqual(library.ranking.map { $0.count }, [4, 3, 3])
        var old = try XCTUnwrap(library.history.last)
        old.note = "After rain"
        library.update(old)
        XCTAssertEqual(library.history.last?.note, old.note)
        XCTAssertTrue(library.current.note.isEmpty)
        XCTAssertNoThrow(try library.validated())
    }

    func testInvalidRollsAndEditsAreRejected() {
        var library = Library()
        library.current.filmID = Film.all.count
        XCTAssertThrowsError(try library.validated())
        library.current = Roll(capacity: 12)
        XCTAssertThrowsError(try library.validated())
        library.current = Roll(shots: (0..<24).map { _ in Shot() })
        XCTAssertThrowsError(try library.validated())
        let duplicate = Shot()
        library.current = Roll(shots: [duplicate, duplicate])
        XCTAssertThrowsError(try library.validated())
        for edit in [Edit(strength: -1), Edit(exposure: 2.1), Edit(grain: 3), Edit(leak: -0.1),
                     Edit(stamp: 7), Edit(frame: 9), Edit(lens: -1), Edit(lens: 7)] {
            library.current = Roll(shots: [Shot(edit: edit)])
            XCTAssertThrowsError(try library.validated())
        }
    }

    private func temporaryDisk() throws -> PhotoDisk {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: parent) }
        let disk = PhotoDisk(root: parent.appendingPathComponent("Library", isDirectory: true))
        _ = try disk.load()
        return disk
    }

    private func addPhoto(_ color: UIColor, to library: inout Library, disk: PhotoDisk) throws -> Shot {
        let size = CGSize(width: 120, height: 80)
        let data = UIGraphicsImageRenderer(size: size).pngData { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let shot = Shot(edit: Edit(stamp: 0, frame: 1))
        try disk.process(shot, film: library.current.film, source: data)
        XCTAssertNil(library.append(shot))
        try disk.store(library)
        return shot
    }

    func testExportDoesNotConsumeFramesOrReduceBatchLimit() throws {
        let disk = try temporaryDisk()
        var library = try disk.load()
        let shot = try addPhoto(.orange, to: &library, disk: disk)
        let free = Access(pro: false)
        let unlocked = Access(pro: true)
        for _ in 0..<2 {
            try autoreleasepool {
                XCTAssertFalse(try Data(contentsOf: disk.url(shot.result)).isEmpty)
                let sheet = try disk.sheet(library.current)
                XCTAssertNotNil(sheet.jpegData(compressionQuality: 0.9))
                if unlocked.pdf { XCTAssertFalse(ContactSheet.pdf(sheet).isEmpty) }
            }
            let saved = try disk.load()
            XCTAssertEqual(saved.count, 1)
            XCTAssertEqual(saved.current.remaining, 23)
            XCTAssertTrue(free.batch(6))
            XCTAssertTrue(unlocked.batch(36))
        }
    }

    func testBackupRestoresOriginalsPrintsSettingsAndThumbnails() throws {
        let disk = try temporaryDisk()
        var library = try disk.load()
        library.current.place = "Kyoto"
        library.current.note = "雨のあと"
        library.settings = Settings(originals: false, prints: true, sound: false, stamp: false, format: 2, lens: 3)
        let older = try addPhoto(.red, to: &library, disk: disk)
        let archived = try XCTUnwrap(library.develop())
        library.current.filmID = 1
        let latest = try addPhoto(.blue, to: &library, disk: disk)
        let shots = [older, latest]
        let originals = try shots.map { try Data(contentsOf: disk.url($0.original)) }
        let prints = try shots.map { try Data(contentsOf: disk.url($0.result)) }
        let backup = try disk.backup(library)
        defer { try? FileManager.default.removeItem(at: backup) }

        for shot in shots { disk.remove(shot, original: true) }
        try disk.store(Library())
        let restored = try disk.restore(from: backup)
        XCTAssertEqual(restored.settings, library.settings)
        XCTAssertEqual(restored.current.id, library.current.id)
        XCTAssertEqual(restored.current.shots.first?.id, latest.id)
        XCTAssertEqual(restored.history.first?.id, archived)
        XCTAssertEqual(restored.history.first?.place, "Kyoto")
        XCTAssertEqual(restored.history.first?.note, "雨のあと")
        XCTAssertEqual(try disk.load().count, 2)
        for (i, shot) in shots.enumerated() {
            XCTAssertEqual(try Data(contentsOf: disk.url(shot.original)), originals[i])
            XCTAssertEqual(try Data(contentsOf: disk.url(shot.result)), prints[i])
            XCTAssertGreaterThan(try disk.image(shot.thumb, maxSide: 480).size.width, 0)
        }
    }

    func testDamagedBackupLeavesLiveLibraryUntouched() throws {
        let disk = try temporaryDisk()
        var library = try disk.load()
        _ = try addPhoto(.orange, to: &library, disk: disk)
        let backup = try disk.backup(library)
        defer { try? FileManager.default.removeItem(at: backup) }
        let data = try Data(contentsOf: backup)
        var changed = data
        changed[changed.count - 1] ^= 1
        let newest = try addPhoto(.purple, to: &library, disk: disk)
        let activeBytes = try Data(contentsOf: disk.url(newest.original))
        for broken in [Data(data.prefix(3)), Data(data.dropLast()), changed, data + Data([1])] {
            try broken.write(to: backup, options: .atomic)
            XCTAssertThrowsError(try disk.restore(from: backup))
            let intact = try disk.load()
            XCTAssertEqual(intact.count, 2)
            XCTAssertEqual(intact.current.shots.last?.id, newest.id)
            XCTAssertEqual(try Data(contentsOf: disk.url(newest.original)), activeBytes)
        }
    }

    func testInterruptedReplacementRecoversPreviousDirectory() throws {
        let disk = try temporaryDisk()
        var library = try disk.load()
        let shot = try addPhoto(.orange, to: &library, disk: disk)
        try FileManager.default.moveItem(at: disk.root, to: disk.previous)
        let recovered = try disk.load()
        XCTAssertEqual(recovered.current.shots.first?.id, shot.id)
        XCTAssertNoThrow(try disk.image(shot.result, maxSide: 120))
    }

    func testCaptureRecoveryCanReplayOnlyOnce() throws {
        let disk = try temporaryDisk()
        let library = try disk.load()
        let shot = Shot(edit: Edit(stamp: 0, lens: 1))
        let data = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 80)).pngData { ctx in
            UIColor.orange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
        }
        try disk.expose(data, shot: shot, on: library.current)
        XCTAssertEqual(try Data(contentsOf: disk.url(shot.original)), data)
        XCTAssertEqual(try disk.load().count, 0)
        let recovered = disk.recover(try disk.load())
        XCTAssertEqual(recovered.library.current.remaining, 23)
        XCTAssertEqual(recovered.shots.first?.edit.lens, 1)
        XCTAssertNoThrow(try disk.image(shot.result, maxSide: 80))
        try disk.expose(data, shot: shot, on: library.current)
        XCTAssertTrue(disk.recover(try disk.load()).shots.isEmpty)
        XCTAssertEqual(try disk.load().count, 1)
    }
}
