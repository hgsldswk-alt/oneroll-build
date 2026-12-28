import SwiftUI

@MainActor
struct FilmsScreen: View {
    @EnvironmentObject private var model: RollModel
    @State private var pending: (id: Int, size: Int)?
    @State private var confirm = false
    @State private var category: Int?
    @Environment(\.dynamicTypeSize) private var type

    private var selection: [Film] {
        guard let category else { return Film.all }
        return Film.all.filter { $0.category == category }
    }

    var body: some View {
        Desk(title: "胶卷盒") {
            loaded
            HStack(spacing: 8) {
                ArtObject("FilmCase")
                    .frame(width: 42, height: 40)
                    .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
                    .accessibilityHidden(true)
                Text("全部胶卷").font(.title3.bold())
                Text(verbatim: "\(Film.all.count)").font(.headline.monospacedDigit()).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if !model.pro {
                    Button("解锁全部") { model.paywall = true }.font(.subheadline.bold())
                        .frame(minHeight: 44)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    categoryButton(nil, label: String(localized: "全部"))
                    ForEach(Film.categories.indices, id: \.self) { index in
                        categoryButton(index, label: Film.categories[index])
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 150 : 96), spacing: 10)], spacing: 12) {
                ForEach(selection) { film in card(film) }
            }
        }
        .alert("先洗出当前卷？", isPresented: $confirm) {
            Button("洗卷并更换") {
                if let pending { model.loadFilm(pending.id, capacity: pending.size) }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("这卷照片会留在回忆里，新卷从第一张开始。") }
    }

    private func categoryButton(_ index: Int?, label: String) -> some View {
        let active = category == index
        return Button { category = index } label: {
            Text(verbatim: label).font(.subheadline.bold())
                .foregroundStyle(active ? Color.ink : Color.linen)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(active ? Color.amber : .graphite, in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("category-\(index ?? -1)")
    }

    private var loaded: some View {
        VStack(spacing: 15) {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                FilmCanister(film: model.film).frame(width: 76, height: 120)
                    .rotationEffect(.degrees(-6))
                    .shadow(color: .black.opacity(0.75), radius: 7, x: 3, y: 6)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: model.film.name).font(.title2.bold()).foregroundStyle(Color.linen)
                    Meter(roll: model.current)
                    Picker("每卷张数", selection: Binding(get: { model.current.capacity },
                          set: { select(model.film, size: $0) })) {
                        Text("24 张").tag(24)
                        Text("36 张").tag(36)
                    }
                    .pickerStyle(.segmented)
                    .background {
                        ArtSurface("BrushedSilver").background(Color(white: 0.8)).clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .environment(\.colorScheme, .light)
                }
            }
            layout {
                Button { model.tab = .camera } label: { Label("去拍照", systemImage: "camera.fill") }
                    .buttonStyle(ActionStyle()).accessibilityIdentifier("open-camera")
                Button { model.tab = .roll } label: { Label("看本卷", systemImage: "film") }
                    .buttonStyle(ActionStyle(primary: false))
            }
        }
        .padding(14)
        .filmPanel()
    }

    private func select(_ film: Film, size: Int) {
        guard model.access.film(film.id) else { model.paywall = true; return }
        guard model.film.id != film.id || size != model.current.capacity else { return }
        if model.current.shots.isEmpty { model.loadFilm(film.id, capacity: size) }
        else { pending = (film.id, size); confirm = true }
    }

    private func card(_ film: Film) -> some View {
        let active = model.film.id == film.id
        let locked = !model.access.film(film.id)
        return Button { select(film, size: model.current.capacity) } label: {
            VStack(spacing: 0) {
                FilmCanister(film: film).frame(width: 56, height: 88)
                    .shadow(color: .black.opacity(0.75), radius: 5, x: 2, y: 4)
                    .padding(.vertical, 12)
                    .accessibilityHidden(true)
                Text(verbatim: film.name)
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.ink)
                    .lineLimit(2).minimumScaleFactor(0.78)
                    .padding(.horizontal, 3).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background {
                        if active { Color.amber }
                        else { ArtSurface("BrushedSilver").background(Color(white: 0.8)) }
                    }
            }
            .frame(maxWidth: .infinity)
            .background(active ? film.color.opacity(0.12) : Color.black.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(active ? Color.amber : .white.opacity(0.18), lineWidth: active ? 2 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if locked || active {
                    Image(systemName: locked ? "lock.fill" : "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(active ? Color.amber : Color.linen).padding(7)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: film.name))
        .accessibilityValue(locked ? Text("高级版") : active ? Text("已装入") : Text("可用"))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("film-\(film.id)")
    }
}
