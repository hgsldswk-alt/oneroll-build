import SwiftUI

@MainActor
struct EditorScreen: View {
    let roll: Roll
    let shot: Shot
    @State private var edit: Edit
    @State private var original: UIImage?
    @State private var preview: UIImage?
    @State private var comparing = false
    @State private var failed = false
    @State private var panel = 0
    @State private var outgoing: Outgoing?
    @State private var discard = false
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: RollModel

    init(roll: Roll, shot: Shot) {
        self.roll = roll
        self.shot = shot
        _edit = State(initialValue: shot.edit)
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 12) {
                photograph
                    .frame(height: max(120, geo.size.height * 0.45))
                    .filmStrip()
                    .shadow(color: .black.opacity(0.7), radius: 6, y: 5)
                Picker("编辑工具", selection: $panel) {
                    Text("调色").tag(0)
                    Text("日期戳").tag(1)
                    Text("相框").tag(2)
                    Text("镜头").tag(3)
                }
                .pickerStyle(.segmented)
                .background {
                    ArtSurface("BrushedSilver").background(Color(white: 0.8)).clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .environment(\.colorScheme, .light)
                ScrollView {
                    if panel == 0 {
                        VStack(spacing: 5) {
                            adjustment("强度", value: $edit.strength, range: 0...1)
                            adjustment("曝光", value: $edit.exposure, range: -2...2, ev: true)
                            adjustment("颗粒", value: $edit.grain, range: 0...2)
                            adjustment("漏光", value: $edit.leak, range: 0...2)
                        }
                    } else { choices }
                }
                HStack {
                    Button { edit = shot.edit } label: { Label("重置", systemImage: "arrow.counterclockwise") }
                    Spacer()
                    Menu {
                        Button("保存成片到相册") { export(save: true) }
                        Button("原片存进相册") { export(save: true, source: true) }
                        Button("分享成片") { export(save: false) }
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }.disabled(preview == nil)
                }.font(.headline).frame(minHeight: 44)
            }
            .frame(maxWidth: 660)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
        }
        .background { ArtSurface("Leather").ignoresSafeArea() }
        .navigationTitle(roll.film.name)
        .navigationBarBackButtonHidden(edit != shot.edit)
        .toolbar {
            if edit != shot.edit {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { discard = true } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    Task {
                        if edit == shot.edit { dismiss() }
                        else if await model.apply(edit, to: shot, rollID: roll.id) { dismiss() }
                    }
                }.disabled(preview == nil).accessibilityIdentifier("finish-edit")
            }
        }
        .alert("放弃本次修改？", isPresented: $discard) {
            Button("放弃", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
        .sheet(item: $outgoing) { SharePanel(item: $0) }
        .task(id: edit) { await redraw() }
    }

    private var photograph: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.black
            if let value = comparing ? original : preview {
                Image(uiImage: value).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("单张预览").accessibilityIdentifier("edit-preview")
            } else if failed {
                Text("无法读取照片").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            Button { comparing.toggle() } label: {
                Image(systemName: comparing ? "circle.lefthalf.filled" : "rectangle.on.rectangle")
                    .foregroundStyle(.white).frame(width: 44, height: 44)
                    .background(.black.opacity(0.6), in: Circle())
            }
            .accessibilityLabel(comparing ? Text("查看成片") : Text("查看原片"))
            .padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }

    private func adjustment(_ title: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>, ev: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.subheadline).frame(minWidth: 56, alignment: .leading)
            Slider(value: value, in: range, step: ev ? 0.1 : 0.01) { Text(title) }
            Text(verbatim: ev ? String(format: "%+.1f", value.wrappedValue) :
                    String(format: "%.0f%%", value.wrappedValue * 100))
                .font(.caption.monospacedDigit()).foregroundStyle(Color.amber)
                .frame(minWidth: 44, alignment: .trailing)
        }.frame(minHeight: 40)
    }

    private var choices: some View {
        let stamp = panel == 1
        let names = stamp ? Edit.stampNames : (panel == 2 ? Edit.frameNames : Lens.names)
        let active = stamp ? edit.stamp : (panel == 2 ? edit.frame : edit.lens)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 8)], spacing: 10) {
            ForEach(names.indices, id: \.self) { i in
                let selected = i == active
                let locked = panel == 2 && !model.access.frame(i)
                Button {
                    if locked { model.paywall = true }
                    else if stamp { edit.stamp = i }
                    else if panel == 2 { edit.frame = i }
                    else { edit.lens = i }
                } label: {
                    HStack(spacing: 5) {
                        if locked { Image(systemName: "lock.fill").font(.caption) }
                        Text(verbatim: names[i]).font(.subheadline.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(selected ? Color.amber : Color.graphite, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(selected ? Color.ink : .linen)
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func redraw() async {
        let disk = model.disk, film = roll.film, edit = self.edit
        let format = edit == shot.edit ? shot.format : model.settings.format
        if original != nil { try? await Task.sleep(for: .milliseconds(65)) }
        guard !Task.isCancelled else { return }
        let pair = await Task.detached(priority: .userInitiated) { [original, shot] () -> (UIImage, UIImage)? in
            guard let source = original ?? (try? disk.image(shot.original, maxSide: 1250)),
                  let value = FilmEngine.render(source, film: film, edit: edit, date: shot.date, format: format) else { return nil }
            return (source, value)
        }.value
        guard !Task.isCancelled else { return }
        failed = pair == nil
        original = pair?.0
        preview = pair?.1
        comparing = false
    }

    private func export(save: Bool, source: Bool = false) {
        guard !model.busy else { return }
        let disk = model.disk, prefs = model.settings, film = roll.film
        let unchanged = edit == shot.edit
        if !source && !unchanged && (!model.access.frame(edit.frame) || !model.access.film(film.id)) {
            model.paywall = true
            return
        }
        model.busy = true
        Task {
            defer { model.busy = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) { [edit, shot] in
                    if source || unchanged { return try Data(contentsOf: disk.url(source ? shot.original : shot.result)) }
                    let full = try disk.image(shot.original, maxSide: 3840)
                    guard let value = FilmEngine.render(full, film: film, edit: edit, date: shot.date, format: prefs.format),
                          let data = value.jpegData(compressionQuality: 0.95) else { throw DiskError.render }
                    return data
                }.value
                if save { await model.saveToAlbum(data) }
                else { outgoing = try await Task.detached { try Outgoing.make(data, ext: "jpg") }.value }
            } catch { model.message(String(localized: "导出失败，请检查剩余空间。")) }
        }
    }
}
