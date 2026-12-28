import SwiftUI

@main
@MainActor
struct OneRollApp: App {
    @StateObject private var model = RollModel()

    var body: some Scene {
        WindowGroup {
            Darkroom()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(Color.amber)
        }
    }
}

@MainActor
struct Darkroom: View {
    @EnvironmentObject private var model: RollModel
    @Environment(\.scenePhase) private var phase
    @State private var pending: URL?
    @State private var artPrepared = false

    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            if model.ready && artPrepared {
                navigation
                    .disabled(model.busy || model.paywall)
                    .accessibilityHidden(model.paywall)
                if model.paywall {
                    Paywall()
                        .transition(.move(edge: .bottom))
                }
                if model.busy && model.total == 0 && model.tab != .camera {
                    ProgressView().padding(24).background(.regularMaterial, in: Circle())
                }
            } else {
                ProgressView().controlSize(.large)
            }
            if let notice = model.notice {
                VStack {
                    Spacer()
                    Text(verbatim: notice)
                        .font(.callout.bold()).multilineTextAlignment(.center)
                        .padding().background(.thickMaterial, in: RoundedRectangle(cornerRadius: 18))
                        .padding(.horizontal).padding(.bottom, 68)
                        .accessibilityAddTraits(.isStaticText)
                }
                .allowsHitTesting(false)
            }
        }
        .task {
            async let prepare: Void = ArtStore.shared.preload()
            await model.start()
            await prepare
            artPrepared = true
            if let pending { route(pending) }
        }
        .task { await model.observePurchases() }
        .onChange(of: phase) { _, new in
            if new == .active && model.ready { Task { await model.refreshPurchase() } }
        }
        .onOpenURL { url in
            if model.ready { route(url) } else { pending = url }
        }
    }

    private func route(_ url: URL) {
        guard url.scheme == "oneroll", !model.busy, !model.damaged else { return }
        model.path = []
        model.tab = url.host == "memories" ? .stats : .roll
        if url.host == "memories", model.library.count > 0 { model.path = [.album] }
    }

    private var navigation: some View {
        NavigationStack(path: $model.path) {
            GeometryReader { proxy in
                let layout = CameraLayout(size: proxy.size)
                TabView(selection: $model.tab) {
                    FilmsScreen().tag(Page.films).toolbar(.hidden, for: .tabBar)
                    BatchScreen().tag(Page.batch).toolbar(.hidden, for: .tabBar)
                    CameraScreen().tag(Page.camera).toolbar(.hidden, for: .tabBar)
                    RollScreen().tag(Page.roll).toolbar(.hidden, for: .tabBar)
                    StatsScreen().tag(Page.stats).toolbar(.hidden, for: .tabBar)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if model.tab != .camera {
                        CameraTabs(layout: layout)
                            .frame(maxWidth: .infinity)
                            .background { ArtSurface("BrushedSilver").ignoresSafeArea(edges: .bottom) }
                    }
                }
            }
            .disabled(model.damaged)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Detail.self) { detail in
                Group {
                    switch detail {
                    case .album: AlbumScreen()
                    case .settings: SettingsScreen()
                    case .roll(let id): RollScreen(historyID: id)
                    case .sheet(let id): PrintScreen(rollID: id)
                    case .editor(let id, let shotID):
                        if let roll = model.roll(id), let shot = roll.shots.first(where: { $0.id == shotID }) {
                            EditorScreen(roll: roll, shot: shot)
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
            }
        }
    }
}

extension Color {
    static let amber = Color(red: 1, green: 0.537, blue: 0.239)
    static let ink = Color(red: 0.055, green: 0.052, blue: 0.05)
    static let graphite = Color(red: 0.127, green: 0.122, blue: 0.118)
    static let linen = Color(red: 0.99, green: 0.955, blue: 0.88)
}

@MainActor
struct Desk<Content: View>: View {
    let title: LocalizedStringKey
    let content: () -> Content
    @EnvironmentObject private var model: RollModel

    init(title: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Text(title)
                        .font(.system(.largeTitle, weight: .black).width(.condensed))
                        .lineLimit(1).minimumScaleFactor(0.58)
                    Spacer(minLength: 0)
                    Button { model.path.append(.settings) } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.title3).frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("设置").accessibilityIdentifier("settings")
                }
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .frame(maxWidth: 816)
                .frame(maxWidth: .infinity)
                .background { ArtSurface("BrushedSilver").background(Color(white: 0.8)) }
                .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                VStack(alignment: .leading, spacing: 18, content: content)
                    .frame(maxWidth: 780)
                    .padding(.horizontal, 18).padding(.bottom, 20)
                    .frame(maxWidth: .infinity)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background { ArtSurface("Leather").background(Color.ink).ignoresSafeArea() }
    }
}

struct ActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var primary = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).multilineTextAlignment(.center)
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Color.ink)
            .background {
                if primary { Color.amber }
                else { ArtSurface("BrushedSilver").background(Color(white: 0.8)) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.32), radius: 3, y: 2)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(enabled ? 1 : 0.55)
    }
}

struct Thumb: View {
    let url: URL
    @State private var image: UIImage?
    private static let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    var body: some View {
        Color.graphite
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .task(id: url) { await loadThumbnail(url) }
    }

    private func loadThumbnail(_ source: URL) async {
        if let hit = Self.cache.object(forKey: source as NSURL) {
            image = hit
            return
        }
        image = nil
        let value = await Task.detached(priority: .userInitiated) {
            UIImage(contentsOfFile: source.path)?.preparingForDisplay()
        }.value
        if let value, let cg = value.cgImage {
            Self.cache.setObject(value, forKey: source as NSURL, cost: cg.bytesPerRow * cg.height)
        }
        if !Task.isCancelled { image = value }
    }
}

struct Meter: View {
    let roll: Roll
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("本卷剩余").font(.subheadline)
                Spacer()
                Text(verbatim: String(format: "%02d", roll.remaining))
                    .font(.system(.title, design: .monospaced).bold())
                    .foregroundStyle(Color.amber).shadow(color: .amber.opacity(0.6), radius: 6)
                Text(verbatim: "/ \(roll.capacity)").font(.subheadline.monospacedDigit())
            }
            HStack(spacing: 2) {
                ForEach(0..<roll.capacity, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(i < roll.shots.count ? Color.amber : Color.white.opacity(0.22))
                }
            }.frame(height: 9).accessibilityHidden(true)
        }
        .foregroundStyle(Color.linen)
        .accessibilityElement(children: .combine)
    }
}
