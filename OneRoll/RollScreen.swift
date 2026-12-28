import SwiftUI

extension View {
    @MainActor func filmPanel() -> some View {
        background {
            ArtSurface("FilmBase").background(Color.ink).overlay(Color.black.opacity(0.38))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.16))
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.4), radius: 4, y: 3)
    }

    @MainActor func filmStrip() -> some View {
        VStack(spacing: 0) {
            ArtSurface("FilmEdge").aspectRatio(24, contentMode: .fit)
            self.padding(.horizontal, 7)
            ArtSurface("FilmEdge").aspectRatio(24, contentMode: .fit).scaleEffect(y: -1)
        }
        .background { ArtSurface("FilmBase").background(Color.ink) }
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    @MainActor func paperLabel() -> some View {
        foregroundStyle(Color.ink)
            .tint(Color.ink)
            .background { ArtSurface("PrintPaper").background(Color.linen) }
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .shadow(color: .black.opacity(0.5), radius: 4, y: 3)
            .environment(\.colorScheme, .light)
    }
}

@MainActor
struct RollScreen: View {
    var historyID: UUID? = nil
    @EnvironmentObject private var model: RollModel
    @State private var editing = false

    private var roll: Roll { historyID.flatMap { model.roll($0) } ?? model.current }

    var body: some View {
        Desk(title: historyID == nil ? "本卷" : "历史胶卷") {
            HStack(spacing: 16) {
                FilmCanister(film: roll.film).frame(width: 54, height: 86)
                    .shadow(color: .black.opacity(0.72), radius: 5, x: 2, y: 5)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: roll.film.name).font(.title3.bold())
                    if historyID == nil { Meter(roll: roll) }
                    else {
                        Text(roll.date, style: .date).foregroundStyle(.secondary)
                        Text("\(roll.shots.count) 张")
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10).padding(.horizontal, 15)
            .filmPanel()
            Button { editing = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.and.ellipse")
                    VStack(alignment: .leading, spacing: 5) {
                        Text(roll.place.isEmpty ? String(localized: "添加地点") : roll.place).font(.headline)
                        Text(roll.note.isEmpty ? String(localized: "写一句话，印在片边") : roll.note)
                            .font(.subheadline).foregroundStyle(Color.ink.opacity(0.8))
                    }
                    Spacer()
                    Image(systemName: "pencil")
                }.padding(14).paperLabel().contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("annotate")
            if roll.shots.isEmpty {
                VStack(spacing: 10) {
                    ArtObject("FilmSpool").frame(width: 146, height: 108)
                        .shadow(color: .black.opacity(0.75), radius: 8, y: 7)
                        .accessibilityHidden(true)
                    Text("第一格还空着").font(.title3.bold())
                    Text("拍满后自动洗出底片条，也可以提前洗卷。")
                        .font(.subheadline).foregroundStyle(Color.linen.opacity(0.85))
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                Button { model.tab = .camera } label: { Label("去拍照", systemImage: "camera.fill") }
                    .buttonStyle(ActionStyle())
            } else {
                if historyID == nil {
                    Text("拍满后自动洗出底片条，也可以提前洗卷。")
                        .font(.subheadline).foregroundStyle(Color.linen.opacity(0.85))
                }
                Button {
                    if historyID == nil { model.develop() }
                    else { model.path.append(.sheet(roll.id)) }
                } label: {
                    Label(historyID == nil ? String(localized: "洗这卷") : String(localized: "查看底片条"),
                          systemImage: "film.stack.fill")
                }
                .buttonStyle(ActionStyle()).accessibilityIdentifier("develop")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 5)], spacing: 6) {
                    ForEach(Array(roll.shots.enumerated()), id: \.element.id) { i, shot in
                        Button { model.path.append(.editor(roll.id, shot.id)) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Thumb(url: model.disk.url(shot.thumb))
                                    .aspectRatio(0.84, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 2))
                                Text(verbatim: String(format: "%02d", i + 1))
                                    .font(.caption2.monospaced().bold())
                                    .foregroundStyle(Color.linen)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("编辑第 \(i + 1) 张")).accessibilityIdentifier("frame-\(i)")
                    }
                }
                .filmStrip()
            }
        }
        .sheet(isPresented: $editing) { CaptionForm(roll: roll) }
    }
}

struct CaptionFields: View {
    @Binding var place: String
    @Binding var note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "mappin.and.ellipse")
                TextField("地点", text: $place, prompt: Text("地点").foregroundColor(.ink.opacity(0.7)))
                    .onChange(of: place) { _, value in place = String(value.prefix(32)) }
            }
            Divider()
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "pencil")
                TextField("写一句话，印在片边", text: $note,
                          prompt: Text("写一句话，印在片边").foregroundColor(.ink.opacity(0.7)), axis: .vertical)
                    .lineLimit(1...4)
                    .onChange(of: note) { _, value in note = String(value.prefix(80)) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .paperLabel()
    }
}

@MainActor
struct CaptionForm: View {
    let roll: Roll
    @State private var place: String
    @State private var note: String
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: RollModel

    init(roll: Roll) {
        self.roll = roll
        _place = State(initialValue: roll.place)
        _note = State(initialValue: roll.note)
    }

    var body: some View {
        NavigationStack {
            ScrollView { CaptionFields(place: $place, note: $note).padding() }
                .background { ArtSurface("Leather").ignoresSafeArea() }
                .navigationTitle("片边文字")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") {
                            model.annotate(roll.id, place: place, note: note)
                            dismiss()
                        }
                    }
                }
        }.presentationDetents([.medium, .large])
    }
}

@MainActor
struct StatsScreen: View {
    @EnvironmentObject private var model: RollModel
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Desk(title: "回忆") {
            totals
            mostUsed
            HStack {
                Text("历史胶卷").font(.title2.bold())
                Spacer()
                Button { model.path.append(.album) } label: {
                    Label("全部照片", systemImage: "square.grid.3x3.fill")
                        .font(.subheadline.bold()).frame(minHeight: 44)
                }
                .accessibilityIdentifier("album")
            }
            if model.library.history.isEmpty {
                VStack(spacing: 12) {
                    ArtObject("FilmCase").frame(width: 125, height: 99)
                        .shadow(color: .black.opacity(0.7), radius: 6, y: 5)
                        .accessibilityHidden(true)
                    Text("还没有洗过的胶卷").font(.headline)
                }.frame(maxWidth: .infinity)
            }
            LazyVStack(spacing: 18) {
                ForEach(model.library.history) { roll in
                    archiveEntry(roll)
                }
            }
        }
    }

    private var totals: some View {
        HStack(spacing: 12) {
            summary("胶卷数", value: model.library.used.count)
            summary("总张数", value: model.library.count)
            if !type.isAccessibilitySize {
                ArtObject("MemoryStack")
                    .frame(width: 90, height: 75)
                    .shadow(color: .black.opacity(0.55), radius: 4, y: 3)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 16)
        .foregroundStyle(Color.ink)
        .background { ArtSurface("BrushedSilver").background(Color(white: 0.8)) }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.5), radius: 5, y: 4)
        .accessibilityElement(children: .combine).accessibilityIdentifier("statistics")
    }

    @ViewBuilder
    private var mostUsed: some View {
        let ranking = model.library.ranking
        if let favorite = ranking.first {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("最常用胶卷").font(.headline)
                    Spacer()
                    Text(verbatim: favorite.film.name).font(.headline).foregroundStyle(Color.linen)
                }
                ForEach(ranking.prefix(5), id: \.film.id) { item in
                    HStack(spacing: 12) {
                        Text(verbatim: item.film.name).font(.caption.bold()).frame(minWidth: 85, alignment: .leading)
                        ProgressView(value: Double(item.count), total: Double(favorite.count))
                            .tint(item.film.color)
                            .frame(minWidth: 32)
                        Text(verbatim: "\(item.count)").font(.subheadline.monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }.padding().filmPanel()
        }
    }

    private func archiveEntry(_ roll: Roll) -> some View {
        Button { model.path.append(.roll(roll.id)) } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(roll.place.isEmpty ? roll.film.name : roll.place).font(.headline)
                    Spacer()
                    Text("\(roll.shots.count) 张").font(.subheadline.bold())
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5)) {
                    ForEach(roll.shots.prefix(5)) { shot in
                        Thumb(url: model.disk.url(shot.thumb)).aspectRatio(0.88, contentMode: .fit)
                    }
                }
                .filmStrip()
                HStack {
                    Text(verbatim: roll.film.name)
                    Spacer()
                    Text(roll.date, style: .date)
                }
                .font(.subheadline)
                .foregroundStyle(Color.ink.opacity(0.8))
            }
            .padding(12).paperLabel().contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func summary(_ label: LocalizedStringKey, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline.weight(.semibold))
            Text(verbatim: String(format: "%02d", value))
                .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                .lineLimit(1).minimumScaleFactor(0.55)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
