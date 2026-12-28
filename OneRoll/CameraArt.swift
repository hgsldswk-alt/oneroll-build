import SwiftUI

actor ArtStore {
    static let shared = ArtStore()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.totalCostLimit = 54 * 1024 * 1024
        cache.countLimit = 30
    }

    func load(_ name: String) -> UIImage? {
        if let hit = cache.object(forKey: name as NSString) { return hit }
        return autoreleasepool {
            guard let original = UIImage(named: name) else { return nil }
            let image = original.preparingForDisplay() ?? original
            if let cg = image.cgImage {
                cache.setObject(image, forKey: name as NSString, cost: cg.bytesPerRow * cg.height)
            }
            return image
        }
    }

    func preload() {
        for name in ["CameraBody", "Shutter", "Canister0", "Leather", "TabRail", "BrushedSilver", "FilmBase"] {
            if Task.isCancelled { break }
            _ = load(name)
        }
    }
}

private struct RasterArt: View {
    let name: String
    let mode: ContentMode
    @State private var loaded: (name: String, image: UIImage)?

    var body: some View {
        Color.clear.overlay {
            if let loaded, loaded.name == name {
                Image(uiImage: loaded.image)
                    .resizable()
                    .aspectRatio(contentMode: mode)
            }
        }
        .clipped().accessibilityHidden(true).allowsHitTesting(false)
        .task(id: name) {
            let image = await ArtStore.shared.load(name)
            if !Task.isCancelled { loaded = image.map { (name, $0) } }
        }
    }
}

struct ArtObject: View {
    private let name: String
    init(_ name: String) { self.name = name }
    var body: some View { RasterArt(name: name, mode: .fit) }
}

struct ArtSurface: View {
    private let name: String
    init(_ name: String) { self.name = name }
    var body: some View { RasterArt(name: name, mode: .fill) }
}

struct FilmCanister: View {
    let film: Film

    var body: some View {
        GeometryReader { proxy in
            let height = min(proxy.size.height, proxy.size.width / 0.63)
            let width = height * 0.63
            ZStack {
                ArtObject("Canister\(film.category)")
                Text(verbatim: film.name)
                    .font(.system(size: height * 0.13, weight: .heavy).width(.condensed))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1).minimumScaleFactor(0.42).allowsTightening(true)
                    .frame(width: height * 0.66, height: width * 0.32)
                    .rotationEffect(.degrees(90))
                    .position(x: width * 0.33, y: height * 0.54)
            }
            .frame(width: width, height: height)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .accessibilityHidden(true)
    }
}

struct CameraLayout {
    let width: CGFloat
    let height: CGFloat
    var nativeHeight: CGFloat { width * 16 / 9 }
    var extra: CGFloat { max(0, height - nativeHeight) }
    var railHeight: CGFloat { nativeHeight * 0.135 }
    var shutterSide: CGFloat { width * 0.236 }
    var shutterCenter: CGPoint { CGPoint(x: width * 0.777, y: nativeHeight * 0.475 + extra * 0.28) }
    var counterCenter: CGPoint { CGPoint(x: width * 0.777, y: nativeHeight * 0.288) }
    var bayCenter: CGPoint { CGPoint(x: width * 0.816, y: nativeHeight * 0.71 + extra) }
    var finder: CGRect {
        let rect = CameraGeometry.finder
        return CGRect(x: rect.minX * width, y: rect.minY * nativeHeight,
                      width: rect.width * width, height: rect.height * nativeHeight)
    }

    init(size: CGSize) {
        height = max(0, size.height)
        width = max(0, min(size.width, height * 9 / 16))
    }

    static func focus(_ point: CGPoint, in size: CGSize, aspect: CGFloat) -> CGPoint {
        let w = max(size.width, size.height * aspect)
        let h = w / aspect
        return CGPoint(x: 0.5 + (point.x - size.width / 2) / w,
                       y: 0.5 + (point.y - size.height / 2) / h)
    }
}

struct CameraBack: View {
    let layout: CameraLayout
    @State private var bodyImage: CGImage?

    var body: some View {
        let h = layout.nativeHeight
        let lowerCut = max(0.48, CameraGeometry.finder.maxY + 0.024)
        Color.clear.overlay {
            if let bodyImage, layout.width > 0 {
                Image(decorative: bodyImage, scale: CGFloat(bodyImage.width) / layout.width)
                    .resizable(capInsets: EdgeInsets(top: h * lowerCut, leading: 0,
                                                    bottom: h * 0.435, trailing: 0))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task { bodyImage = await ArtStore.shared.load("CameraBody")?.cgImage }
    }
}

@MainActor
struct CameraTabs: View {
    @EnvironmentObject private var model: RollModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let layout: CameraLayout
    var embedded = false

    var body: some View {
        let w = layout.width
        let h = layout.railHeight
        HStack(spacing: 0) {
            tab(.films, "胶卷盒", "cylinder.fill")
            tab(.batch, "冲洗", "square.stack.fill")
            tab(.camera, "相机", "camera.fill")
            tab(.roll, "本卷", "film.fill")
            tab(.stats, "回忆", "rectangle.stack.fill")
        }
        .frame(width: w * 0.84, height: h * 0.59)
        .frame(width: w, height: h)
        .background {
            if !embedded { ArtSurface("TabRail") }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: model.tab)
    }

    private func tab(_ page: Page, _ title: LocalizedStringKey, _ icon: String) -> some View {
        let selected = model.tab == page
        let w = layout.width
        return Button { model.tab = page } label: {
            VStack(spacing: min(5, w * 0.007)) {
                Image(systemName: icon)
                    .font(.system(size: min(35, w * 0.052), weight: .semibold))
                    .frame(height: min(40, w * 0.061))
                Text(title).font(.system(size: min(20, w * 0.031), weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7).allowsTightening(true)
                    .padding(.horizontal, 2)
            }
            .foregroundStyle(selected ? Color.ink : Color(white: 0.34))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: w * 0.05, style: .continuous)
                        .fill(.white).shadow(color: .black.opacity(0.17), radius: 3, y: 2)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selected)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tab-\(String(describing: page))")
    }
}
