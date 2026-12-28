import SwiftUI
import StoreKit
import UniformTypeIdentifiers

@MainActor
struct SettingsScreen: View {
    @EnvironmentObject private var model: RollModel
    @State private var importing = false
    @State private var pending: URL?
    @State private var confirm = false
    @State private var outgoing: Outgoing?

    var body: some View {
        Form {
            if model.damaged {
                Section {
                    Text("无法读取图库。原文件已保留，请从备份恢复。")
                }
            } else {
                Section {
                    Toggle("自动保存原片", isOn: $model.settings.originals)
                    Toggle("自动保存成片", isOn: $model.settings.prints)
                } header: { Text("系统相册") } footer: {
                    Text("应用内始终保留原片和成片。从相册导入的原片也会另存一份。")
                }
                Section {
                    Toggle("过片音效", isOn: $model.settings.sound)
                    Toggle("日期戳", isOn: $model.settings.stamp)
                    Picker("日期格式", selection: $model.settings.format) {
                        Text("年.月.日").tag(0)
                        Text("月.日.年").tag(1)
                        Text("日.月.年").tag(2)
                    }
                } header: { Text("拍摄") } footer: {
                    Text("系统快门声由设备和所在地区决定。")
                }
            }
            Section {
                if !model.damaged {
                    Button { backup() } label: { Label("导出备份", systemImage: "square.and.arrow.up") }
                }
                Button { importing = true } label: { Label("从文件恢复", systemImage: "arrow.clockwise.icloud") }
            } header: { Text("备份与恢复") } footer: {
                Text("备份包含胶卷、照片和设置，请妥善保管。购买记录需从商店恢复。")
            }.disabled(model.demo)
            Section {
                if model.pro {
                    Label("已解锁高级版", systemImage: "checkmark.seal.fill")
                } else {
                    Button("升级高级版") { model.paywall = true }
                }
                Button("恢复购买") { Task { await model.purchase(restore: true) } }
                    .disabled(model.purchasing || model.demo)
            }
            Section {
                if let url = URL(string: "mailto:2522855586@qq.com?subject=One%20Roll%201.0%20Feedback") {
                    Link(destination: url) { Label("意见反馈", systemImage: "envelope") }
                }
                LabeledContent("一卷胶片", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
            }
        }
        .scrollContentBackground(.hidden)
        .background { ArtSurface("Leather").ignoresSafeArea() }
        .navigationTitle("设置")
        .navigationBarBackButtonHidden(model.damaged)
        .sheet(item: $outgoing) { SharePanel(item: $0) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): pending = url; confirm = true
            case .failure: model.message(String(localized: "无法打开文件。"))
            }
        }
        .alert("替换本机图库？", isPresented: $confirm) {
            Button("恢复并替换", role: .destructive) {
                if let pending { Task { await model.restore(pending) } }
            }
            Button("取消", role: .cancel) { pending = nil }
        } message: { Text("当前胶卷、历史照片和设置都会被备份覆盖。系统相册不会改变。") }
    }

    private func backup() {
        guard !model.busy else { return }
        model.busy = true
        let disk = model.disk, library = model.library
        Task {
            defer { model.busy = false }
            do {
                let file = try await Task.detached(priority: .userInitiated) { try disk.backup(library) }.value
                outgoing = Outgoing(file: file)
            } catch { model.message(String(localized: "导出失败，请检查剩余空间。")) }
        }
    }
}

@MainActor
struct Paywall: View {
    @EnvironmentObject private var model: RollModel
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("一卷胶片").font(.title2.weight(.heavy)).foregroundStyle(Color.ink)
                Spacer()
                Button { model.paywall = false } label: {
                    Image(systemName: "xmark").font(.headline)
                        .frame(width: 44, height: 44).background(Color.ink, in: Circle())
                }.foregroundStyle(Color.linen).accessibilityLabel("关闭").accessibilityIdentifier("close-paywall")
            }
            .padding(.leading, 17).padding(.trailing, 6).padding(.vertical, 6)
            .background { ArtSurface("BrushedSilver").background(Color(white: 0.8)) }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    collection
                    Text("解锁整间暗房").font(.largeTitle.weight(.bold)).foregroundStyle(Color.linen)
                    benefit("film.stack", "8 大类，全部 80 款胶卷")
                    benefit("photo.stack", "批量冲洗不限次数，每次最多 36 张")
                    benefit("rectangle.inset.filled", "全部 8 种相框")
                    benefit("doc.richtext", "底片条导出 PDF")
                }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 12)
            }
            VStack(spacing: 5) {
                Text("一次买断，无订阅").font(.subheadline).foregroundStyle(Color.linen.opacity(0.85))
                Button {
                    Task { await model.purchase(restore: false) }
                } label: {
                    if model.purchasing { ProgressView().tint(.black) }
                    else if let price = model.demo ? "US$4.99" : model.product?.displayPrice {
                        Text("买断 \(price)")
                    } else { Text("获取价格") }
                }.buttonStyle(ActionStyle()).disabled(model.purchasing).allowsHitTesting(!model.demo)
                HStack {
                    Button("恢复购买") { Task { await model.purchase(restore: true) } }
                        .disabled(model.purchasing || model.demo)
                    Spacer()
                    Button("继续免费使用") { model.paywall = false }
                }.font(.subheadline.bold()).frame(minHeight: 44)
            }
        }
        .frame(maxWidth: 540).padding(.horizontal, 22).padding(.top, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ArtSurface("Leather").ignoresSafeArea() }
        .task { await model.loadPrice() }
    }

    private var collection: some View {
        GeometryReader { geo in
            let width = min(86, geo.size.width * 0.22)
            ZStack {
                ForEach(-2...2, id: \.self) { n in
                    FilmCanister(film: Film.all[[3, 1, 0, 4, 2][n + 2]])
                        .frame(width: width, height: width * 1.59)
                        .rotationEffect(.degrees(Double(n * 11)))
                        .offset(x: CGFloat(n) * width * 0.7, y: CGFloat(abs(n)) * 9)
                        .shadow(color: .black.opacity(0.8), radius: 7, x: 2, y: 6)
                        .zIndex(Double(3 - abs(n)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: 185)
        .accessibilityHidden(true)
    }

    private func benefit(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol).foregroundStyle(Color.amber).frame(width: 29)
            Text(text).font(.body.weight(.medium))
        }.accessibilityElement(children: .combine)
    }
}
