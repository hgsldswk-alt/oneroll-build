import SwiftUI

struct Outgoing: Identifiable {
    let id = UUID()
    let file: URL

    static func make(_ data: Data, ext: String) throws -> Outgoing {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("OneRoll-\(UUID().uuidString)").appendingPathExtension(ext)
        try data.write(to: url, options: .atomic)
        return Outgoing(file: url)
    }
}

struct SharePanel: UIViewControllerRepresentable {
    let item: Outgoing

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [item.file], applicationActivities: nil)
        controller.completionWithItemsHandler = { [file = item.file] _, _, _, _ in
            try? FileManager.default.removeItem(at: file)
        }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

@MainActor
struct PrintScreen: View {
    let rollID: UUID
    @EnvironmentObject private var model: RollModel
    @State private var image: UIImage?
    @State private var enlarging = false
    @State private var editing = false
    @State private var outgoing: Outgoing?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        Group {
            if let roll = model.roll(rollID) {
                VStack(spacing: 12) {
                    if let image {
                        printView(image, roll: roll)
                        HStack(spacing: 10) {
                            Button { export(image, save: true) } label: { Label("保存", systemImage: "square.and.arrow.down") }
                                .buttonStyle(ActionStyle(primary: false))
                                .accessibilityIdentifier("save-sheet")
                            Button { export(image, pdf: true) } label: {
                                Label("PDF", systemImage: model.access.pdf ? "doc" : "lock.fill")
                            }.buttonStyle(ActionStyle(primary: false))
                            Button { export(image) } label: { Label("分享", systemImage: "square.and.arrow.up") }
                                .buttonStyle(ActionStyle()).accessibilityIdentifier("share-sheet")
                        }
                        .padding(.horizontal)
                        .frame(maxWidth: 680)
                    } else if failed {
                        ContentUnavailableView("无法生成底片条", systemImage: "photo.stack")
                        Button("重试") { retry += 1 }
                    } else {
                        ProgressView("正在制作底片条").frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding(.vertical, 12)
                .task(id: [roll.place, roll.note, String(retry)]) {
                    await prepareSheet(for: roll)
                }
                .sheet(isPresented: $editing) { CaptionForm(roll: roll) }
            }
        }
        .background { ArtSurface("Leather").ignoresSafeArea() }
        .navigationTitle("底片条")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { enlarging.toggle() } label: {
                    Image(systemName: enlarging ? "minus.magnifyingglass" : "plus.magnifyingglass")
                }.accessibilityLabel("切换放大")
                Button { editing = true } label: { Label("片边文字", systemImage: "square.and.pencil") }
            }
        }
        .sheet(item: $outgoing) { SharePanel(item: $0) }
    }

    private func prepareSheet(for roll: Roll) async {
        failed = false
        image = nil
        let disk = model.disk
        let value = await Task.detached(priority: .userInitiated) { try? disk.sheet(roll) }.value
        guard !Task.isCancelled else { return }
        image = value
        failed = value == nil
    }

    private func printView(_ image: UIImage, roll: Roll) -> some View {
        GeometryReader { geo in
            let scale = min(max(1, geo.size.width - 28) / image.size.width,
                            max(1, geo.size.height - 16) / image.size.height)
            let ratio: CGFloat = enlarging ? 2.5 : 1
            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                Image(uiImage: image).resizable()
                    .frame(width: image.size.width * scale * ratio, height: image.size.height * scale * ratio)
                    .shadow(color: .black.opacity(0.65), radius: 7, y: 6)
                    .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                    .accessibilityLabel("底片条")
                    .accessibilityValue(Text(verbatim: [roll.film.name, roll.date.formatted(date: .long, time: .omitted),
                                                         roll.place, roll.note].joined(separator: " ")))
                    .accessibilityIdentifier("contact-sheet")
                    .onTapGesture(count: 2) { enlarging.toggle() }
            }
        }
    }

    private func export(_ image: UIImage, pdf: Bool = false, save: Bool = false) {
        if pdf && !model.access.pdf { model.paywall = true; return }
        guard !model.busy else { return }
        model.busy = true
        Task {
            defer { model.busy = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    if pdf { return ContactSheet.pdf(image) }
                    guard let jpeg = image.jpegData(compressionQuality: 0.96) else { throw DiskError.render }
                    return jpeg
                }.value
                if save { await model.saveToAlbum(data) }
                else { outgoing = try await Task.detached { try Outgoing.make(data, ext: pdf ? "pdf" : "jpg") }.value }
            } catch { model.message(String(localized: "导出失败，请检查剩余空间。")) }
        }
    }
}
