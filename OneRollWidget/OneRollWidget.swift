import ActivityKit
import SwiftUI
import ImageIO
import UIKit
import WidgetKit

private enum MiniArt {
    static let edge = prepared("MiniFilmEdge")
    static let silver = prepared("MiniSilver")
    static let leather = prepared("MiniLeather")
    static let canister = prepared("MiniCanister")

    private static func prepared(_ name: String) -> UIImage? {
        guard let image = UIImage(named: name) else { return nil }
        return image.preparingForDisplay() ?? image
    }

    static func memory(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 600,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image)
    }
}

private struct RollEntry: TimelineEntry {
    let date: Date
    let remaining: Int?
    let capacity: Int
    let photo: UIImage?
    let trim: UIImage?
    let leather: UIImage?
    let canister: UIImage?

    init(date: Date, remaining: Int?, capacity: Int, photo: UIImage?, showsPhoto: Bool) {
        self.date = date
        self.remaining = remaining
        self.capacity = capacity
        self.photo = photo
        trim = showsPhoto ? MiniArt.edge : MiniArt.silver
        leather = photo == nil ? MiniArt.leather : nil
        canister = photo == nil ? MiniArt.canister : nil
    }
}

private struct Provider: TimelineProvider {
    typealias Entry = RollEntry
    let showsPhoto: Bool

    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), remaining: 16, capacity: 24, photo: nil, showsPhoto: showsPhoto)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        let state = WidgetSnapshot.read()
        let image = showsPhoto ? state?.memories.randomElement() : nil
        completion(makeEntry(Date(), state, image))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let state = WidgetSnapshot.read()
        let now = Date()
        let photos: [Data] = showsPhoto ? (state?.memories.shuffled() ?? []) : []
        let entries = photos.enumerated().map { index, data in
            autoreleasepool { makeEntry(now.addingTimeInterval(Double(index) * 10800), state, data) }
        }
        if entries.isEmpty {
            completion(Timeline(entries: [makeEntry(now, state, nil)], policy: .after(now.addingTimeInterval(3600))))
        } else {
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(Double(entries.count) * 10800))))
        }
    }

    private func makeEntry(_ date: Date, _ state: WidgetSnapshot?, _ data: Data?) -> Entry {
        Entry(date: date, remaining: state?.remaining, capacity: state?.capacity ?? 24,
              photo: data.flatMap(MiniArt.memory), showsPhoto: showsPhoto)
    }
}

private let amber = Color(red: 1, green: 0.54, blue: 0.24)
private let darkroom = Color(red: 0.09, green: 0.08, blue: 0.075)

private struct Surface: View {
    let image: UIImage?

    var body: some View {
        darkroom
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

private struct MemoryCard: View {
    let entry: RollEntry

    var body: some View {
        VStack(spacing: 0) {
            Surface(image: entry.trim).frame(height: 15)
            if let photo = entry.photo {
                GeometryReader { proxy in
                    Image(uiImage: photo)
                        .resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .privacySensitive()
                        .accessibilityLabel(Text("胶片回忆"))
                }
            } else {
                VStack(spacing: 8) {
                    if let canister = entry.canister {
                        Image(uiImage: canister).resizable().scaledToFit()
                            .frame(maxHeight: 56).accessibilityHidden(true)
                    }
                    Text("拍下第一张照片").font(.caption.bold()).multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.75)
                }
                .foregroundStyle(amber)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Surface(image: entry.trim).frame(height: 15).scaleEffect(y: -1)
        }
        .containerBackground(for: .widget) { Surface(image: entry.leather) }
        .widgetURL(URL(string: "oneroll://memories"))
    }
}

private struct CounterCard: View {
    let entry: RollEntry

    var body: some View {
        GeometryReader { proxy in
            let inset = min(19, proxy.size.width * 0.085)
            let height = proxy.size.height
            VStack(alignment: .leading, spacing: 0) {
                Text("本卷剩余")
                    .font(.subheadline.bold())
                    .foregroundStyle(entry.trim == nil ? Color.white : Color.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .padding(.horizontal, inset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: height * 0.26)
                    .background { Surface(image: entry.trim) }
                HStack(spacing: 5) {
                    if let remaining = entry.remaining {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(verbatim: String(format: "%02ld", remaining))
                                .font(.system(size: height * 0.33, weight: .semibold).monospacedDigit())
                                .foregroundStyle(amber)
                            Text(verbatim: "/\(entry.capacity)")
                                .font(.headline.monospacedDigit())
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("还可以拍 \(remaining) 张"))
                    } else {
                        Text("打开应用装入胶卷")
                            .font(.footnote.bold()).lineLimit(3).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                    if let canister = entry.canister {
                        Image(uiImage: canister).resizable().scaledToFit()
                            .frame(width: min(proxy.size.width * 0.22, height * 0.3), height: height * 0.48)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxHeight: .infinity)
                .padding(.horizontal, inset)
                if let remaining = entry.remaining {
                    HStack(spacing: 1) {
                        ForEach(0..<entry.capacity, id: \.self) { index in
                            Rectangle().fill(index < entry.capacity - remaining ? amber : .white.opacity(0.26))
                        }
                    }
                    .frame(height: 8)
                    .padding(.horizontal, inset)
                    .padding(.bottom, height * 0.095)
                    .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { Surface(image: entry.leather) }
        .widgetURL(URL(string: "oneroll://roll"))
    }
}

private struct MemoryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OneRoll.Memories", provider: Provider(showsPhoto: true)) { entry in
            MemoryCard(entry: entry)
        }
        .configurationDisplayName(Text("胶片回忆"))
        .description(Text("随机看看你拍过的照片。"))
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct CounterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OneRoll.Counter", provider: Provider(showsPhoto: false)) { entry in
            CounterCard(entry: entry)
        }
        .configurationDisplayName(Text("本卷剩余"))
        .description(Text("看这一卷还能拍多少张。"))
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct DevelopmentWidget: Widget {
    private let badge: UIImage?

    init() {
        let size = CGSize(width: 60, height: 93)
        if let thumbnail = MiniArt.canister?.preparingThumbnail(of: size)?.cgImage {
            badge = UIImage(cgImage: thumbnail, scale: 3, orientation: .up)
        } else {
            badge = nil
        }
    }

    private func canister(height: CGFloat) -> some View {
        Group {
            if let badge {
                Image(uiImage: badge).resizable().scaledToFit()
                    .frame(width: height * 0.65, height: height)
                    .accessibilityHidden(true)
            }
        }
    }

    private func progress(_ completed: Int, _ total: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("正在冲洗 \(completed) / \(total)")
                .font(.headline.monospacedDigit()).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
            ProgressView(value: Double(completed), total: Double(total)).tint(amber)
        }
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DevelopmentAttributes.self) { context in
            HStack(spacing: 14) {
                canister(height: 40)
                progress(context.state.completed, context.attributes.total)
            }
            .padding(18)
            .activityBackgroundTint(darkroom)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let completed = context.state.completed
            let total = context.attributes.total
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { canister(height: 29) }
                DynamicIslandExpandedRegion(.center) {
                    Text("一卷胶片").font(.headline).foregroundStyle(amber)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    progress(completed, total).padding(.horizontal, 8).padding(.bottom, 6)
                }
            } compactLeading: {
                canister(height: 20)
            } compactTrailing: {
                Text(verbatim: "\(completed)/\(total)").font(.caption2.monospacedDigit())
            } minimal: {
                canister(height: 20)
            }
            .keylineTint(amber)
        }
    }
}

@main
struct OneRollWidget: WidgetBundle {
    private let development = DevelopmentWidget()

    var body: some Widget {
        MemoryWidget()
        CounterWidget()
        development
    }
}
