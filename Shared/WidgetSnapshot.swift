import Foundation
import ImageIO
import UIKit
import WidgetKit

struct WidgetSnapshot: Codable {
    let remaining: Int
    let capacity: Int
    let filmID: Int
    let memories: [Data]

    static let group = "group.com.hgsldswk.oneroll"
    private static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("widget-v1.plist")
    }

    static func read() -> WidgetSnapshot? {
        guard let file, let data = try? Data(contentsOf: file),
              let state = try? PropertyListDecoder().decode(Self.self, from: data),
              [24, 36].contains(state.capacity), (0...state.capacity).contains(state.remaining),
              state.memories.count <= 6 else { return nil }
        return state
    }

    static func write(remaining: Int, capacity: Int, filmID: Int, memories: [URL]) {
        guard let file else { return }
        let photos = memories.shuffled().prefix(6).compactMap { url in
            autoreleasepool { thumbnail(url) }
        }
        let snapshot = Self(remaining: remaining, capacity: capacity, filmID: filmID, memories: photos)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            try encoder.encode(snapshot).write(to: file, options: [
                .atomic, .completeFileProtectionUntilFirstUserAuthentication
            ])
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            return
        }
    }

    static func thumbnail(_ url: URL) -> Data? {
        guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 600
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.86)
    }
}
