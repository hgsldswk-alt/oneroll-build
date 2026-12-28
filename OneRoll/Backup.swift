import Foundation
import CryptoKit

extension PhotoDisk {
    private static let header = Data("ONEROLL-1\n".utf8)

    func backup(_ library: Library) throws -> URL {
        let fm = FileManager.default
        let file = fm.temporaryDirectory.appendingPathComponent("OneRoll-\(UUID().uuidString).oneroll")
        do {
            try Self.header.write(to: file)
            let out = try FileHandle(forWritingTo: file)
            defer { try? out.close() }
            try out.seekToEnd()
            func write(_ data: Data) throws {
                var size = UInt64(data.count).bigEndian
                try withUnsafeBytes(of: &size) { try out.write(contentsOf: Data($0)) }
                try out.write(contentsOf: Data(SHA256.hash(data: data)))
                try out.write(contentsOf: data)
            }
            try write(JSONEncoder().encode(library))
            for roll in library.rolls {
                for shot in roll.shots {
                    for fileName in [shot.original, shot.result] {
                        try autoreleasepool { try write(Data(contentsOf: url(fileName), options: .mappedIfSafe)) }
                    }
                }
            }
            try out.synchronize()
            return file
        } catch {
            try? fm.removeItem(at: file)
            throw error
        }
    }

    func restore(from file: URL) throws -> Library {
        let access = file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        guard try input.read(upToCount: Self.header.count) == Self.header else { throw DiskError.invalid }
        func read(limit: Int) throws -> Data {
            guard let size = try input.read(upToCount: 8), size.count == 8 else { throw DiskError.invalid }
            let n = size.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            guard n > 0, n <= UInt64(limit), let digest = try input.read(upToCount: 32),
                  let data = try input.read(upToCount: Int(n)), data.count == Int(n),
                  Data(SHA256.hash(data: data)) == digest else { throw DiskError.invalid }
            return data
        }

        let library = try JSONDecoder().decode(Library.self, from: read(limit: 64 << 20)).validated()
        let fm = FileManager.default
        let stage = PhotoDisk(root: root.deletingLastPathComponent().appendingPathComponent(UUID().uuidString))
        try fm.createDirectory(at: stage.root, withIntermediateDirectories: true)
        defer { if fm.fileExists(atPath: stage.root.path) { try? fm.removeItem(at: stage.root) } }
        for roll in library.rolls {
            for shot in roll.shots {
                try autoreleasepool {
                    let original = try read(limit: 512 << 20)
                    _ = try Self.decode(original, maxSide: 64)
                    try original.write(to: stage.url(shot.original))
                }
                try autoreleasepool {
                    let result = try read(limit: 512 << 20)
                    try stage.makeThumb(result, shot: shot)
                    try result.write(to: stage.url(shot.result))
                }
            }
        }
        guard try (input.read(upToCount: 1) ?? Data()).isEmpty else { throw DiskError.invalid }
        try stage.store(library)
        if fm.fileExists(atPath: previous.path) { try fm.removeItem(at: previous) }
        let hadLibrary = fm.fileExists(atPath: root.path)
        if hadLibrary { try fm.moveItem(at: root, to: previous) }
        do { try fm.moveItem(at: stage.root, to: root) }
        catch {
            if hadLibrary { try? fm.moveItem(at: previous, to: root) }
            throw error
        }
        if hadLibrary { try? fm.removeItem(at: previous) }
        return library
    }
}
