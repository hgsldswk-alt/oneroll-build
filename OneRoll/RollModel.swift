import SwiftUI
import PhotosUI
import StoreKit

enum Page: Hashable { case films, batch, camera, roll, stats }
enum Detail: Hashable { case roll(UUID), sheet(UUID), editor(UUID, UUID), album, settings }

@MainActor
final class RollModel: ObservableObject {
    let disk: PhotoDisk
    let state: Demo?
    var demo: Bool { state != nil }

    @Published private(set) var library = Library()
    @Published var tab = Page.camera
    @Published var path: [Detail] = []
    @Published var paywall = false
    @Published var ready = false
    @Published var damaged = false
    @Published var busy = false
    @Published var progress = 0
    @Published var total = 0
    @Published var notice: String?
    @Published var product: Product?
    @Published var pro = false
    @Published var purchasing = false
    private var messageTask: Task<Void, Never>?
    private let widgetQueue = DispatchQueue(label: "OneRoll.widget", qos: .utility)

    var current: Roll { library.current }
    var film: Film { current.film }
    var access: Access { Access(pro: pro) }
    var settings: Settings {
        get { library.settings }
        set {
            guard !busy else { return }
            var copy = library
            copy.settings = newValue
            _ = commit(copy, refresh: false)
        }
    }

    init(state: Demo? = Demo.fromArguments()) {
        self.state = state
        disk = PhotoDisk.local(demo: state != nil)
    }

    func start() async {
        guard !ready else { return }
        do {
            let disk = self.disk
            if let state {
                library = try await Task.detached(priority: .userInitiated) { try Sample.seed(disk) }.value
                pro = state != .films && state != .paywall
                switch state {
                case .films: tab = .films
                case .camera: tab = .camera
                case .roll: tab = .roll
                case .batch: tab = .batch
                case .stats: tab = .stats
                case .sheet: tab = .stats; path = [.sheet(library.history[0].id)]
                case .editor: tab = .roll; path = [.editor(current.id, current.shots[0].id)]
                case .paywall: paywall = true
                }
            } else {
                await DevelopmentActivity.clearInterruptedBatches()
                let opened = try await Task.detached { disk.recover(try disk.load()) }.value
                library = opened.library
                refreshWidget()
                if !opened.shots.isEmpty {
                    await autoSave(opened.shots, settings: settings)
                }
                await refreshPurchase()
                if !UserDefaults.standard.bool(forKey: "presentedUnlock") {
                    paywall = !pro
                    UserDefaults.standard.set(true, forKey: "presentedUnlock")
                }
            }
        } catch {
            damaged = true
            path = [.settings]
            message(String(localized: "无法读取图库。原文件已保留，请从备份恢复。"))
        }
        ready = true
    }

    func message(_ text: String) {
        messageTask?.cancel()
        notice = text
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    private func refreshWidget() {
        guard !demo else { return }
        widgetQueue.async { [disk, library] in disk.syncWidget(library) }
    }

    private func commit(_ copy: Library, refresh: Bool = true) -> Bool {
        guard !damaged else { return false }
        do {
            try disk.store(copy)
            library = copy
            if refresh { refreshWidget() }
            return true
        } catch {
            message(String(localized: "写入失败，请检查剩余空间。"))
            return false
        }
    }

    func roll(_ id: UUID) -> Roll? { library.rolls.first { $0.id == id } }

    func loadFilm(_ id: Int, capacity: Int) {
        guard !busy, [24, 36].contains(capacity) else { return }
        guard access.film(id) else { paywall = true; return }
        var copy = library
        let developed = copy.develop()
        copy.current.filmID = id
        copy.current.capacity = capacity
        if commit(copy), let developed { path.append(.sheet(developed)) }
    }

    func annotate(_ id: UUID, place: String, note: String) {
        guard !busy, var roll = roll(id) else { return }
        roll.place = String(place.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        roll.note = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        var copy = library
        copy.update(roll)
        _ = commit(copy, refresh: false)
    }

    func develop() {
        guard !busy else { return }
        var copy = library
        if let id = copy.develop(), commit(copy) { path.append(.sheet(id)) }
    }

    func capture(_ image: UIImage, edit: Edit, source: Data? = nil) async {
        guard !busy, !damaged else { return }
        guard access.film(self.film.id), access.frame(edit.frame) else { paywall = true; return }
        busy = true
        defer { busy = false }
        let shot = Shot(date: demo ? Sample.date : Date(), edit: edit, format: settings.format)
        let disk = self.disk, roll = current
        do {
            try await Task.detached(priority: .userInitiated) {
                guard let data = source ?? image.jpegData(compressionQuality: 0.99) else { throw DiskError.unreadable }
                try disk.expose(data, shot: shot, on: roll)
            }.value
        } catch {
            message(String(localized: "这张没有保存，请检查空间后再拍。"))
            return
        }
        do {
            try await Task.detached(priority: .userInitiated) { try disk.process(shot, film: roll.film) }.value
            var copy = library
            let completed = copy.append(shot)
            guard commit(copy) else { throw DiskError.render }
            disk.finish(shot)
            if let completed { path.append(.sheet(completed)) }
            await autoSave([shot], settings: settings)
        } catch { message(String(localized: "原片已保存。请检查剩余空间，下次启动会重试冲洗。")) }
    }

    private func autoSave(_ shots: [Shot], settings: Settings) async {
        guard !demo else { return }
        if !(await PhotoAlbum.save(shots, disk: disk, settings: settings)) {
            message(String(localized: "已存入应用。系统相册写入失败，请检查权限和空间。"))
        }
    }

    func batch(_ items: [PhotosPickerItem], place: String, note: String) async -> Bool {
        guard !busy, !damaged else { return false }
        let count = demo ? 24 : items.count
        guard access.batch(count), access.film(self.film.id) else { paywall = true; return false }
        busy = true
        progress = 0
        total = count
        defer { busy = false; total = 0 }
        let indicator = demo ? nil : DevelopmentActivity(total: count)
        var roll = Roll(filmID: self.film.id, capacity: count <= 24 ? 24 : 36, date: demo ? Sample.date : Date(),
                        place: String(place.prefix(32)), note: String(note.prefix(80)))
        let disk = self.disk, prefs = settings, film = self.film
        do {
            for i in 0..<count {
                let data: Data?
                if demo {
                    data = try await Task.detached { try Sample.image(i).jpegData(compressionQuality: 0.98) }.value
                } else {
                    data = try await items[i].loadTransferable(type: Data.self)
                }
                guard let data else { throw DiskError.unreadable }
                let fallback = roll.date
                let shot = try await Task.detached(priority: .userInitiated) {
                    var shot = Shot(date: PhotoDisk.taken(data) ?? fallback, format: prefs.format)
                    shot.edit.stamp = prefs.stamp ? 1 : 0
                    shot.edit.lens = prefs.lens
                    try disk.process(shot, film: film, source: data)
                    return shot
                }.value
                roll.shots.append(shot)
                progress = i + 1
                await indicator?.report(progress)
            }
            var copy = library
            copy.history.insert(roll, at: 0)
            guard commit(copy) else { throw DiskError.render }
            await indicator?.finish()
            await autoSave(roll.shots, settings: prefs)
            path.append(.sheet(roll.id))
            return true
        } catch {
            await indicator?.finish()
            for shot in roll.shots { disk.remove(shot, original: true) }
            message(String(localized: "本批未保存，请检查照片是否可用和剩余空间。"))
            return false
        }
    }

    func apply(_ edit: Edit, to shot: Shot, rollID: UUID) async -> Bool {
        guard !busy, var roll = roll(rollID),
              let i = roll.shots.firstIndex(where: { $0.id == shot.id }) else { return false }
        guard access.frame(edit.frame), access.film(roll.filmID) else { paywall = true; return false }
        busy = true
        defer { busy = false }
        var next = shot
        next.edit = edit
        next.printID = UUID()
        next.format = settings.format
        let film = roll.film
        do {
            try await Task.detached(priority: .userInitiated) { [disk, next] in
                try disk.process(next, film: film)
            }.value
            roll.shots[i] = next
            var copy = library
            copy.update(roll)
            guard commit(copy) else { disk.remove(next, original: false); return false }
            disk.remove(shot, original: false)
            var prefs = settings
            prefs.originals = false
            await autoSave([next], settings: prefs)
            return true
        } catch {
            message(String(localized: "无法冲洗这张照片，原片已保留。"))
            return false
        }
    }

    func saveToAlbum(_ data: Data) async {
        guard !demo else { message(String(localized: "演示模式不会写入系统相册。")); return }
        let ok = await PhotoAlbum.save([data])
        message(ok ? String(localized: "已存进相册") : String(localized: "保存失败，请在系统设置中允许添加照片。"))
    }

    func restore(_ url: URL) async {
        guard !busy, !demo else { return }
        busy = true
        defer { busy = false }
        do {
            library = try await Task.detached { [disk] in try disk.restore(from: url) }.value
            damaged = false
            refreshWidget()
            path = []
            tab = .films
            message(String(localized: "图库和设置已恢复"))
        } catch { message(String(localized: "备份无法读取，原图库未更改。")) }
    }
}
