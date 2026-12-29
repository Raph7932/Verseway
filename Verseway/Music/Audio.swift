import SwiftUI
import AVFoundation
import MediaPlayer
import Observation

enum Assets {
    static var bundle: Bundle {
        #if SWIFT_PACKAGE
        return .module
        #else
        return .main
        #endif
    }

    static func file(_ name: String, _ ext: String) -> URL? {
        bundle.url(forResource: name, withExtension: ext)
        ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "Media")
    }
    static func image(_ name: String) -> UIImage? {
        guard let url = file(name, "png") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

enum LocalShelf {
    static func root() throws -> URL {
        var folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true)
            .appendingPathComponent("Verseway", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                               attributes: [.protectionKey: FileProtectionType.complete])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        return folder
    }

    static func file(_ name: String) -> URL? {
        guard name == (name as NSString).lastPathComponent, name != ".", name != ".." else { return nil }
        return try? root().appendingPathComponent(name)
    }

    static func read<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        guard let url = file(name), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    @discardableResult static func save<T: Encodable>(_ value: T, _ name: String) -> Bool {
        guard let url = file(name) else { return false }
        do {
            try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtection])
            return true
        } catch { return false }
    }
}

@MainActor
final class Covers {
    static let shared = Covers()
    private let cache = NSCache<NSString, UIImage>()
    private var missing: Set<String> = []
    private var swatches: [String: Int] = [:]
    private let atlas = Assets.image("Covers")?.cgImage
    private var items: [UInt64: MPMediaItem] = [:]
    private init() { cache.countLimit = 120 }

    func register(_ item: MPMediaItem) {
        items[item.persistentID] = item
        let key = "library-\(item.persistentID)"
        if missing.remove(key) != nil { swatches[key] = nil }
    }
    func forget(_ song: Song) {
        cache.removeObject(forKey: song.id as NSString)
        missing.remove(song.id)
        swatches[song.id] = nil
    }
    func swatch(_ song: Song) -> Int? {
        if let code = swatches[song.id] { return code < 0 ? nil : code }
        guard let raster = image(song)?.cgImage else {
            swatches[song.id] = -1
            return nil
        }
        var rgba = [UInt8](repeating: 0, count: 16 * 16 * 4)
        rgba.withUnsafeMutableBytes { pixels in
            guard let context = CGContext(data: pixels.baseAddress, width: 16, height: 16,
                bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.interpolationQuality = .medium
            context.draw(raster, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        let tone = AlbumColour.rgb(rgba)
        swatches[song.id] = tone ?? -1
        return tone
    }
    func item(_ persistentID: UInt64) -> MPMediaItem? {
        guard MPMediaLibrary.authorizationStatus() == .authorized else { return nil }
        if let match = items[persistentID] { return match }
        let filter = MPMediaPropertyPredicate(value: NSNumber(value: persistentID), forProperty: MPMediaItemPropertyPersistentID)
        let match = MPMediaQuery(filterPredicates: [filter]).items?.first
        if let match { register(match) }
        return match
    }

    func image(_ song: Song) -> UIImage? {
        let key = song.id as NSString
        if let cover = cache.object(forKey: key) { return cover }
        // Files without embedded artwork are common. Avoid opening the same missing JPEG every frame.
        if missing.contains(song.id) { return nil }
        var result: UIImage?
        if song.asset != nil, let atlas {
            let column = song.hue % 3, row = song.hue / 3
            let w = atlas.width / 3, h = atlas.height / 2
            let region = CGRect(x: column * w + 2, y: row * h + 2, width: w - 4, height: h - 4)
            if let square = atlas.cropping(to: region) { result = UIImage(cgImage: square) }
        } else if let persistent = song.persistentID {
            result = item(persistent)?.artwork?.image(at: CGSize(width: 240, height: 240))
        } else if let file = song.file, let url = LocalShelf.file(file + ".jpg") {
            result = UIImage(contentsOfFile: url.path)
        }
        if let result { cache.setObject(result, forKey: key) }
        else { missing.insert(song.id) }
        return result
    }
}

struct MusicList: Identifiable {
    let id: String
    let title: String
    let items: [MPMediaItem]

    @MainActor func tracks(starting: Int = 0) -> [Song] {
        guard !items.isEmpty else { return [] }
        let i = starting.clamped(0, items.count - 1)
        let rotated = items[i...] + items[..<i]
        return rotated.enumerated().compactMap { index, item in
            let duration = item.playbackDuration
            guard duration.isFinite, duration > 1 else { return nil }
            Covers.shared.register(item)
            let hue = index % 5
            return Song(id: "library-\(item.persistentID)", title: item.title ?? "Untitled",
                        artist: item.artist ?? "Music library", duration: duration, hue: hue,
                        persistentID: item.persistentID)
        }
    }
}

@MainActor @Observable
final class MusicLibrary {
    var collections: [MusicList] = []
    var files = LocalShelf.read("imports.json", as: [Song].self) ?? []
    var loading = false
    var problem: String?
    var authorization = MPMediaLibrary.authorizationStatus()
    var all = MusicList(id: "all", title: "All songs", items: [])

    func request() async {
        guard !loading else { return }
        problem = nil
        loading = true
        defer { loading = false }
        if MPMediaLibrary.authorizationStatus() == .notDetermined {
            authorization = await withCheckedContinuation { completion in
                MPMediaLibrary.requestAuthorization { value in completion.resume(returning: value) }
            }
        } else { authorization = MPMediaLibrary.authorizationStatus() }
        guard authorization == .authorized else {
            problem = "Music access is off. You can allow it in Settings, import audio from Files, or use the demo."
            return
        }
        await Task.yield()
        let songs = MPMediaQuery.songs().items ?? []
        all = MusicList(id: "all", title: "All songs", items: songs)
        collections = (MPMediaQuery.playlists().collections ?? []).compactMap { entry in
            guard let list = entry as? MPMediaPlaylist, !list.items.isEmpty else { return nil }
            return MusicList(id: String(list.persistentID), title: list.name ?? "Playlist", items: list.items)
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if songs.isEmpty && collections.isEmpty {
            problem = "No library songs were found on this device. Add music in the Music app or choose audio in Files."
        }
    }

    func add(_ urls: [URL]) async -> [Song] {
        guard !loading else { return [] }
        loading = true
        problem = nil
        defer { loading = false }
        var success: [Song] = []
        for url in urls {
            guard !Task.isCancelled else { break }
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            let asset = AVURLAsset(url: url)
            guard let duration = try? await asset.load(.duration).seconds, duration.isFinite,
                  duration >= 1, duration <= 86400, (try? await asset.load(.isPlayable)) == true,
                  (try? await asset.load(.hasProtectedContent)) == false else { continue }
            let fields = (try? await asset.load(.commonMetadata)) ?? []
            let title = try? await fields.first(where: { $0.commonKey == .commonKeyTitle })?.load(.stringValue)
            let artist = try? await fields.first(where: { $0.commonKey == .commonKeyArtist })?.load(.stringValue)
            let artwork = try? await fields.first(where: { $0.commonKey == .commonKeyArtwork })?.load(.dataValue)
            let key = UUID().uuidString
            let name = key + "." + url.pathExtension.lowercased()
            guard let destination = LocalShelf.file(name) else { continue }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try FileManager.default.copyItem(at: url, to: destination)
                    try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete],
                                                         ofItemAtPath: destination.path)
                }.value
                if let artwork, let img = UIImage(data: artwork),
                   let thumb = await img.byPreparingThumbnail(ofSize: CGSize(width: 360, height: 360)),
                   let jpg = thumb.jpegData(compressionQuality: 0.86), let dest = LocalShelf.file(name + ".jpg") {
                    try? jpg.write(to: dest, options: [.atomic, .completeFileProtection])
                }
                let song = Song(id: key, title: title ?? url.deletingPathExtension().lastPathComponent,
                                artist: artist ?? "On this device", duration: duration, hue: files.count % 5, file: name)
                files.append(song)
                success.append(song)
            } catch {
                // Only the newly generated destination belongs to Verseway. Leave the source untouched.
                try? FileManager.default.removeItem(at: destination)
                continue
            }
        }
        if success.count < urls.count {
            problem = "Imported \(success.count) of \(urls.count). Use playable, unprotected audio files from Files."
        }
        if !LocalShelf.save(files, "imports.json") { problem = "The imported music list could not be saved." }
        return success
    }

    func remove(_ song: Song) throws {
        guard let name = song.file, let url = LocalShelf.file(name), name.hasPrefix(song.id + "."),
              UUID(uuidString: song.id) != nil else { return }
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        if let image = LocalShelf.file(name + ".jpg") { try? FileManager.default.removeItem(at: image) }
        Covers.shared.forget(song)
        files.removeAll { $0.id == song.id }
        if !LocalShelf.save(files, "imports.json") { problem = "Couldn’t update the saved list." }
    }
}

/// A one-item in-app player keeps the user's separate system Up Next queue untouched.
@MainActor
final class Playback: NSObject, AVAudioPlayerDelegate {
    private var clip: AVAudioPlayer?
    private var loweredForVoice = false
    private var player: MPMusicPlayerController?
    private var token = UUID()
    private(set) var active: String?
    private(set) var waiting = false
    private var previousTime = 0.0
    private var stalledSince: Date?
    private var started: Date?
    var onFinish: (() -> Void)?
    var onError: ((String) -> Void)?
    var onPause: (() -> Void)?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted),
            name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged),
            name: AVAudioSession.routeChangeNotification, object: nil)
    }

    @objc nonisolated private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              raw == AVAudioSession.InterruptionType.began.rawValue else { return }
        Task { @MainActor [weak self] in self?.onPause?() }
    }
    @objc nonisolated private func routeChanged(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
        Task { @MainActor [weak self] in self?.onPause?() }
    }

    func start(_ song: Song, at offset: Double) {
        stop()
        let expected = token
        active = song.id
        previousTime = offset
        started = Date()
        if let id = song.persistentID {
            guard let item = Covers.shared.item(id) else {
                fail("This song isn’t available in your library. Choose a different track or allow Music access.")
                return
            }
            let controller = MPMusicPlayerController.applicationMusicPlayer
            player = controller
            waiting = true
            controller.setQueue(with: MPMediaItemCollection(items: [item]))
            controller.repeatMode = .none
            controller.shuffleMode = .off
            controller.prepareToPlay { [weak self] error in
                Task { @MainActor in
                    guard let self, self.token == expected, self.waiting, let controller = self.player else { return }
                    self.waiting = false
                    if error != nil {
                        self.fail("Music couldn’t prepare this song. Check your connection or choose a downloaded track.")
                    } else {
                        self.started = Date()
                        if offset > 0 { controller.currentPlaybackTime = offset }
                        controller.play()
                    }
                }
            }
            return
        }
        guard let url = song.asset.flatMap({ Assets.file($0, "m4a") }) ?? song.file.flatMap({ LocalShelf.file($0) }) else {
            fail("This audio file is missing. Choose another track.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            let local = try AVAudioPlayer(contentsOf: url)
            local.delegate = self
            local.volume = loweredForVoice ? 0.29 : 1
            #if DEBUG && targetEnvironment(simulator)
            // The still-screen tests freeze the route clock. Keep the same song if capture is slow.
            if ProcessInfo.processInfo.arguments.contains("-visualCheck") { local.numberOfLoops = -1 }
            #endif
            local.currentTime = offset
            clip = local
            guard local.prepareToPlay(), local.play() else { fail("Unable to start this recording."); return }
        } catch { fail("Couldn’t play this recording. \(error.localizedDescription)") }
    }

    /// Adjust only this app's local recording. Never change the device or music library volume.
    func setSpeaking(_ active: Bool) {
        guard loweredForVoice != active else { return }
        loweredForVoice = active
        clip?.setVolume(active ? 0.29 : 1, fadeDuration: active ? 0.12 : 0.45)
    }

    func sampleTime(duration: Double) -> Double? {
        if let clip, clip.isPlaying { return clip.currentTime.clamped(0, duration) }
        guard let player, let started else { return nil }
        let age = Date().timeIntervalSince(started)
        if waiting {
            if age > 18 { fail("Music is taking too long to load. Try a downloaded track.") }
            return nil
        }
        let time = player.currentPlaybackTime
        if player.playbackState == .playing, time.isFinite, time >= 0 {
            if time > previousTime + 0.01 { stalledSince = nil }
            else if stalledSince == nil { stalledSince = Date() }
            previousTime = time
            if let stalledSince, Date().timeIntervalSince(stalledSince) > 15 {
                fail("Playback stalled. Check your connection or choose a different track.")
                return nil
            }
            return min(duration, time)
        }
        if age > 0.55 && previousTime >= duration - 1.6 {
            self.started = nil
            onFinish?()
        } else if age > 0.8 && player.playbackState == .paused && previousTime > 0.3 {
            onPause?()
        } else if age > 9 && player.playbackState != .playing {
            fail("This song didn’t start. Try a downloaded song or import a file.")
        }
        return nil
    }

    func seek(_ offset: Double) {
        previousTime = offset
        clip?.currentTime = offset
        player?.currentPlaybackTime = offset
    }

    func stop() {
        token = UUID()
        active = nil
        waiting = false
        stalledSince = nil
        started = nil
        clip?.delegate = nil
        clip?.stop()
        clip = nil
        player?.stop()
        player = nil
    }

    func releaseSession() {
        stop()
        loweredForVoice = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    private func fail(_ message: String) { releaseSession(); onError?(message) }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.clip === player else { return }
            if flag { self.onFinish?() } else { self.fail("Playback was interrupted.") }
        }
    }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.clip === player else { return }
            self.fail("This audio file could not be decoded.")
        }
    }
}
