import SwiftUI

@MainActor
struct AlbumScreen: View {
    @EnvironmentObject private var model: RollModel

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 5)], spacing: 5, pinnedViews: [.sectionHeaders]) {
                ForEach(model.library.used) { roll in
                    Section {
                        ForEach(roll.shots) { shot in
                            Button { model.path.append(.editor(roll.id, shot.id)) } label: {
                                Thumb(url: model.disk.url(shot.thumb))
                                    .aspectRatio(1, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: roll.film.name + " " + shot.date.formatted()))
                            .accessibilityIdentifier("album-photo")
                        }
                    } header: {
                        HStack(spacing: 8) {
                            FilmCanister(film: roll.film).frame(width: 24, height: 38)
                                .accessibilityHidden(true)
                            Text(roll.place.isEmpty ? roll.film.name : roll.place).font(.headline)
                            Spacer()
                            Text(roll.date, style: .date).font(.caption.bold())
                        }
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background { ArtSurface("BrushedSilver").background(Color(white: 0.8)) }
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .frame(maxWidth: 780)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
        .background { ArtSurface("Leather").ignoresSafeArea() }
        .overlay {
            if model.library.count == 0 {
                VStack(spacing: 12) {
                    ArtObject("MemoryStack").frame(width: 154, height: 120)
                        .shadow(color: .black.opacity(0.7), radius: 6, y: 5)
                        .accessibilityHidden(true)
                    Text("第一格还空着").font(.headline)
                }
            }
        }
        .navigationTitle("全部照片")
    }
}
