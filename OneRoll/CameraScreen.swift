import SwiftUI

private let finderOrange = Color(red: 1, green: 0.51, blue: 0.18)

@MainActor
struct CameraScreen: View {
    @EnvironmentObject private var model: RollModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var camera = Camera()
    @State private var ev = 0.0
    @State private var grid = false
    @State private var controlsOpen = false
    @State private var fullFrame = false
    @State private var flash = false
    @State private var taking = false
    @State private var failed = false
    @State private var sweep: CGFloat = -1
    @State private var turn = 0.0
    @State private var target: CGPoint?
    @State private var winder = FilmWinder()

    private var live: Bool {
        model.tab == .camera && model.path.isEmpty && !model.paywall && phase == .active
    }

    private var requested: Edit {
        var edit = Edit()
        edit.exposure = ev
        edit.stamp = model.settings.stamp ? 1 : 0
        edit.lens = model.settings.lens
        return edit
    }

    private var visibleRecipe: Camera.Recipe? {
        guard camera.status == .ready, let recipe = camera.displayed,
              recipe.filmID == model.film.id, recipe.requested == requested else { return nil }
        return recipe
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = CameraLayout(size: proxy.size)
            if fullFrame && camera.status == .ready {
                expandedFinder
            } else {
                cameraBack(layout)
                    .frame(width: layout.width, height: layout.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background { ArtSurface("Leather").background(Color.ink).ignoresSafeArea() }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .preferredColorScheme(.dark)
        .task(id: live) {
            guard !Task.isCancelled else { return }
            if live { await start() } else { camera.stop() }
        }
        .onDisappear { camera.stop() }
        .onChange(of: fullFrame) { _, _ in target = nil }
        .onChange(of: requested) { _, edit in camera.update(film: model.film, edit: edit) }
        .onChange(of: model.film.id) { _, _ in camera.update(film: model.film, edit: requested) }
        .onChange(of: camera.canFlash) { _, allowed in if !allowed { flash = false } }
        .alert("拍摄失败，请重试", isPresented: $failed) { Button("好", role: .cancel) {} }
    }

    private func start() async {
        #if targetEnvironment(simulator)
        let useSample = true
        #else
        let useSample = model.demo
        #endif
        var sample: UIImage?
        if useSample {
            let slot = model.demo ? 0 : model.current.shots.count % 7
            sample = await ArtStore.shared.load(slot == 0 ? "FinderCoast" : "sample\(slot)")
            if sample == nil { sample = await ArtStore.shared.load("sample1") }
            guard sample != nil else { failed = true; return }
        }
        guard live, !Task.isCancelled else { return }
        camera.start(film: model.film, edit: requested, sample: sample)
    }

    private func cameraBack(_ layout: CameraLayout) -> some View {
        let w = layout.width
        let h = layout.nativeHeight
        let opening = layout.finder.insetBy(dx: -1.5, dy: -1.5)
        let controlsHeight = h * 0.326 + layout.extra
        return ZStack(alignment: .bottom) {
            finder(size: opening.size)
                .position(x: opening.midX, y: opening.midY)
            CameraBack(layout: layout)
            nameplate(width: w)
                .position(x: w * 0.51, y: h * 0.14)
            counter(side: w * 0.25)
                .position(layout.counterCenter)
            shutter(side: layout.shutterSide)
                .position(layout.shutterCenter)
            Button { model.tab = .films } label: {
                Color.clear
                    .frame(width: w * 0.28, height: h * 0.241)
                    .contentShape(Rectangle())
                    .overlay { FilmCanister(film: model.film).allowsHitTesting(false) }
            }
            .accessibilityLabel("换胶卷")
            .accessibilityValue(Text(verbatim: model.film.name))
            .disabled(taking)
            .position(layout.bayCenter)
            lowerControls
                .frame(width: w * 0.56, height: controlsHeight, alignment: .bottom)
                .position(x: w * 0.327, y: layout.height - h * 0.18 - controlsHeight / 2)
            CameraTabs(layout: layout, embedded: true)
        }
    }

    private func nameplate(width: CGFloat) -> some View {
        let iso = String(model.film.iso)
        let name = model.film.name
        let stock = name.hasSuffix(iso) ? String(name.dropLast(iso.count)).trimmingCharacters(in: .whitespaces) : name
        let capacity = model.current.capacity
        return Button { model.tab = .films } label: {
            (Text(verbatim: stock) + Text("\(capacity)张"))
                .font(.system(size: width * 0.109, weight: .black).width(.condensed))
                .foregroundStyle(Color(white: 0.055))
                .lineLimit(1).minimumScaleFactor(0.46).allowsTightening(true)
                .frame(width: width * 0.814, height: width * 0.158, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("选择胶卷"))
        .accessibilityValue(Text(verbatim: model.film.name))
        .disabled(taking)
    }

    private func counter(side: CGFloat) -> some View {
        Button { model.tab = .roll } label: {
            FrameCounter(remaining: model.current.remaining, capacity: model.current.capacity)
                .frame(width: side, height: side)
        }
        .accessibilityLabel(Text("本卷剩余张数"))
        .accessibilityIdentifier("counter")
        .accessibilityValue(Text(verbatim: "\(model.current.remaining) / \(model.current.capacity)"))
        .disabled(taking)
    }

    private func shutter(side: CGFloat) -> some View {
        Button(action: shoot) {
            Color.clear.frame(width: side, height: side)
                .contentShape(Circle())
                .overlay {
                    CameraShutter(turn: turn, busy: taking || model.busy)
                        .allowsHitTesting(false)
                }
        }
        .accessibilityIdentifier(visibleRecipe != nil ? "shutter" : "shutterUnavailable")
        .accessibilityLabel(Text("拍照"))
        .disabled(visibleRecipe == nil || taking || model.busy || model.current.remaining < 1)
    }

    @ViewBuilder
    private var lowerControls: some View {
        if camera.status == .denied || camera.status == .unavailable {
            ViewThatFits(in: .vertical) {
                fallbackActions
                ScrollView { fallbackActions }
            }
        } else {
            controls
        }
    }

    private var fallbackActions: some View {
        VStack(spacing: 6) {
            if camera.status == .denied {
                Text("请允许使用相机取景").font(.subheadline.bold())
                Button("打开系统设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else {
                Text("相机暂时不可用").font(.subheadline.bold())
                Button("重试") { Task { await start() } }
            }
            Button("从相册冲洗") { model.tab = .batch }
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        .buttonStyle(.bordered).tint(finderOrange)
    }

    private var controls: some View {
        VStack(spacing: 2) {
            if model.settings.lens != 0 {
                Text(verbatim: Lens.names[model.settings.lens])
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.linen)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .shadow(color: .black, radius: 2)
                    .accessibilityHidden(true)
            }
            if controlsOpen {
                VStack(spacing: 0) {
                    CameraMeter(ev: $ev)
                    HStack(spacing: 0) {
                        switchButton("闪光灯", symbol: flash ? "bolt.fill" : "bolt.slash.fill", on: flash) {
                            flash.toggle()
                        }
                        .disabled(!camera.canFlash)
                        Spacer(minLength: 0)
                        switchButton("构图线", symbol: "grid", on: grid) { grid.toggle() }
                        Spacer(minLength: 0)
                        switchButton("日期戳", symbol: "calendar", on: model.settings.stamp) {
                            model.settings.stamp.toggle()
                        }
                    }
                }
                .padding(8)
                .background { ArtSurface("FilmBase").background(Color.ink) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .transition(.opacity)
            }
            HStack(spacing: 0) {
                lensMenu
                Spacer(minLength: 0)
                switchButton("拍摄选项", symbol: "slider.horizontal.3", on: controlsOpen) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { controlsOpen.toggle() }
                }
                .accessibilityIdentifier("camera-controls")
                Spacer(minLength: 0)
                Button { camera.flip() } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                        .rotationEffect(.degrees(camera.front && !reduceMotion ? 360 : 0))
                        .animation(.easeInOut(duration: 0.3), value: camera.front)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("切换前后摄像头")
                .disabled(!camera.canFlip || camera.status != .ready)
                Spacer(minLength: 0)
                Button { fullFrame.toggle() } label: {
                    Image(systemName: fullFrame ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(fullFrame ? Text("返回取景窗") : Text("查看完整画面"))
                .accessibilityIdentifier("camera-full-frame")
                .disabled(camera.status != .ready)
            }
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Color(white: 0.84))
        }
        .disabled(taking)
        .frame(maxWidth: 310)
    }

    private func switchButton(_ label: LocalizedStringKey, symbol: String, on: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(on ? finderOrange : Color(white: 0.83))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(label))
        .accessibilityValue(on ? Text("开") : Text("关"))
        .sensoryFeedback(.selection, trigger: on)
    }

    private var lensMenu: some View {
        let lens = model.settings.lens
        let selection = Binding<Int>(get: { model.settings.lens }, set: { model.settings.lens = $0 })
        return Menu {
            Picker("镜头效果", selection: selection) {
                ForEach(Lens.names.indices, id: \.self) { index in
                    Text(verbatim: Lens.names[index]).tag(index)
                }
            }
        } label: {
            Image(systemName: "camera.aperture")
                .foregroundStyle(lens == 0 ? Color(white: 0.84) : finderOrange)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(lens) * 30))
                .animation(.easeInOut(duration: 0.25), value: lens)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .sensoryFeedback(.selection, trigger: lens)
        .accessibilityLabel(Text("镜头效果"))
        .accessibilityValue(Text(verbatim: Lens.names[lens]))
        .accessibilityIdentifier("camera-lens")
    }

    private var expandedFinder: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let width = min(proxy.size.width, proxy.size.height * camera.previewAspect)
                finder(size: CGSize(width: width, height: width / camera.previewAspect))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            controls.padding(.horizontal, 18)
            shutter(side: 78)
        }
        .padding(.vertical, 8)
    }

    private func finder(size: CGSize) -> some View {
        ZStack {
            Color.black
            if camera.status == .ready {
                FinderImage(feed: camera.feed)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                if grid { FrameGuides() }
                if camera.displayed?.applied.stamp == 1 {
                    DateImprint(demo: model.demo, format: model.settings.format,
                                size: size, fullFrame: fullFrame)
                }
                if let target {
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(finderOrange, lineWidth: 1.5)
                        .frame(width: 36, height: 36)
                        .position(target)
                        .shadow(radius: 2)
                }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { point in
                        guard size.width > 0, size.height > 0, !taking else { return }
                        target = point
                        camera.focus(CameraLayout.focus(point, in: size, aspect: camera.previewAspect))
                    }
                    .task(id: target) {
                        guard target != nil else { return }
                        try? await Task.sleep(for: .milliseconds(850))
                        if !Task.isCancelled { withAnimation { target = nil } }
                    }
                AdvanceCurtain()
                    .offset(x: size.width * sweep)
                    .allowsHitTesting(false)
            } else if camera.status == .idle {
                ProgressView().tint(.white)
            } else {
                Image(systemName: "camera.fill").font(.largeTitle).accessibilityHidden(true)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func shoot() {
        guard !taking && !model.busy && live, let recipe = visibleRecipe else { return }
        guard model.access.film(model.film.id) else { model.paywall = true; return }
        taking = true
        let id = model.current.id
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        Task {
            defer { taking = false }
            guard !model.busy else { return }
            model.busy = true
            let response = await camera.capture(flash: flash, recipe: recipe)
            model.busy = false
            guard let shot = response, model.current.id == id, model.film.id == recipe.filmID else {
                failed = true
                return
            }
            if model.settings.sound { winder.play() }
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 0.33)) {
                    sweep = -sweep
                    turn += 70
                }
            }
            await model.capture(shot.image, edit: recipe.applied, source: shot.data)
            #if targetEnvironment(simulator)
            if live && !model.demo { await start() }
            #endif
        }
    }
}

private struct FinderImage: View {
    @ObservedObject var feed: FinderFeed

    var body: some View {
        if let frame = feed.frame {
            Image(decorative: frame, scale: 1).resizable().scaledToFill().accessibilityHidden(true)
        }
    }
}

private struct FrameGuides: View {
    var body: some View {
        GeometryReader { proxy in
            ForEach(1...2, id: \.self) { index in
                let t = CGFloat(index) / 3
                Rectangle().frame(width: 0.6, height: proxy.size.height)
                    .position(x: proxy.size.width * t, y: proxy.size.height / 2)
                Rectangle().frame(width: proxy.size.width, height: 0.6)
                    .position(x: proxy.size.width / 2, y: proxy.size.height * t)
            }
        }
        .foregroundStyle(.white.opacity(0.58)).shadow(color: .black, radius: 0.5)
        .accessibilityHidden(true)
    }
}

private struct DateImprint: View {
    let demo: Bool
    let format: Int
    let size: CGSize
    let fullFrame: Bool
    @State private var image: UIImage?

    var body: some View {
        let side = min(size.width, size.height)
        Color.clear.overlay(alignment: .bottomTrailing) {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(width: fullFrame ? side * 0.29 : size.width * 0.26)
                    .padding(fullFrame ? side * 0.026 : size.width * 0.062)
            }
        }
        .task(id: format) { await updateStamp() }
        .accessibilityHidden(true)
    }

    private func updateStamp() async {
        let style = format
        repeat {
            let date = demo ? Sample.date : Date()
            let stamp = await Task.detached(priority: .userInitiated) {
                PhotoFinish.digitalStamp(date: date, format: style)
            }.value
            guard !Task.isCancelled else { return }
            image = stamp
            if demo { return }
            try? await Task.sleep(for: .seconds(60))
        } while !Task.isCancelled
    }
}

private struct AdvanceCurtain: View {
    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                ArtSurface("FilmEdge").frame(height: proxy.size.width / 24)
                Spacer()
                ArtSurface("FilmEdge").frame(height: proxy.size.width / 24).scaleEffect(y: -1)
            }
            .background { ArtSurface("FilmBase").background(Color.ink) }
        }
        .accessibilityHidden(true)
    }
}
