import SwiftUI
import PhotosUI

@MainActor
struct BatchScreen: View {
    @EnvironmentObject private var model: RollModel
    @Environment(\.dynamicTypeSize) private var type
    @State private var items = [PhotosPickerItem]()
    @State private var previews: [Int: UIImage] = [:]
    @State private var place = ""
    @State private var note = ""
    private var count: Int { model.demo ? 24 : items.count }

    var body: some View {
        Desk(title: "相册冲洗") {
            VStack(alignment: .leading, spacing: 10) {
                options
                if !model.pro {
                    Button { model.paywall = true } label: {
                        Label("免费每次 6 张，解锁整卷冲洗", systemImage: "lock.fill")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                selectionPreview
                CaptionFields(place: $place, note: $note)
                development
            }
        }
        .onAppear {
            if model.demo { place = model.current.place; note = model.current.note }
        }
        .task(id: items) { await loadPreviews(items) }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 4) {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                                  : AnyLayout(HStackLayout(spacing: 12))
            layout {
                FilmCanister(film: model.film).frame(width: 44, height: 70)
                    .shadow(color: .black.opacity(0.7), radius: 5, x: 2, y: 5)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: model.film.name).font(.headline)
                    Text("一次最多 36 张，另洗成一卷。")
                        .font(.subheadline).foregroundStyle(Color.linen.opacity(0.85))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("换胶卷") { model.tab = .films }
                    .font(.subheadline.bold()).frame(minHeight: 44)
            }
            Divider()
            layout {
                Label("镜头效果", systemImage: "camera.aperture").font(.subheadline.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                Picker("镜头效果", selection: $model.settings.lens) {
                    ForEach(Lens.names.indices, id: \.self) { i in
                        Text(verbatim: Lens.names[i]).tag(i)
                    }
                }.pickerStyle(.menu)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .filmPanel()
    }

    @ViewBuilder
    private var selectionPreview: some View {
        if count == 0 {
            picker
        } else {
            HStack {
                Text("已选 \(count) 张").font(.title3.bold())
                Spacer()
                if !model.demo { picker }
            }
            let samples: [Shot] = model.demo ? model.library.used.filter { $0.filmID == model.film.id }.flatMap(\.shots) : []
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 4) {
                ForEach(0..<count, id: \.self) { i in
                    Group {
                        if !samples.isEmpty {
                            let shot = samples[(i * 7) % samples.count]
                            Thumb(url: model.disk.url(shot.thumb))
                        } else {
                            Color.graphite.overlay {
                                if let image = previews[i] { Image(uiImage: image).resizable().scaledToFill() }
                                else { Image(systemName: "photo").foregroundStyle(.secondary) }
                            }.clipped()
                        }
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                }
            }
            .filmStrip()
        }
    }

    @ViewBuilder
    private var development: some View {
        if model.total > 0 {
            ProgressView(value: Double(model.progress), total: Double(model.total)) {
                Text("正在冲洗 \(model.progress) / \(model.total)")
            }
            .padding(.vertical)
        } else if count > 0 {
            Button {
                Task {
                    if await model.batch(items, place: place, note: note) {
                        items = []
                        place = ""
                        note = ""
                    }
                }
            } label: {
                Label("一起冲洗 \(count) 张", systemImage: "photo.stack.fill")
            }.buttonStyle(ActionStyle()).accessibilityIdentifier("batch-start")
        }
    }

    private func loadPreviews(_ selection: [PhotosPickerItem]) async {
        previews = [:]
        for (i, item) in selection.enumerated() {
            guard !Task.isCancelled, !model.busy else { return }
            guard let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled else { continue }
            let image = await Task.detached(priority: .utility) { try? PhotoDisk.decode(data, maxSide: 240) }.value
            guard !Task.isCancelled else { return }
            previews[i] = image
        }
    }

    private var picker: some View {
        PhotosPicker(selection: $items, maxSelectionCount: model.access.batchLimit, selectionBehavior: .ordered,
                     matching: .images, preferredItemEncoding: .current) {
            if items.isEmpty {
                VStack(spacing: 12) {
                    ArtObject("DevelopTank")
                        .frame(width: 140, height: 113)
                        .shadow(color: .black.opacity(0.7), radius: 6, y: 5)
                        .accessibilityHidden(true)
                    Label("选择相册照片", systemImage: "photo.badge.plus")
                        .font(.headline)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 46)
                        .foregroundStyle(Color.ink)
                        .background(Color.amber, in: Capsule())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            } else { Text("重新选择") }
        }
    }
}
