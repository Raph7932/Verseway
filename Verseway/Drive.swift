import SwiftUI
import CoreLocation
import MapKit
import AVFoundation
import Observation

enum Page { case places, plan, trip, arrived, streets }
enum Panel: String, Identifiable {
    case music, settings, search, queue, route, streets, marker
    var id: String { rawValue }
}

@MainActor @Observable
final class Drive {
    var page: Page = .plan
    var panel: Panel?
    var trip = London.home
    var choices = London.favourites[0]
    var expanded = false
    var elapsed = 0.0
    var manual = false
    var overview = false
    var recenterID = 0
    var music = Soundtrack()
    var playlist = "Drive home"
    var playing = false
    var staying = false
    var pausedTour = false
    var songEnded = false
    var currentPreview: Slice?
    var currentMemory: UUID?
    var previousPage: Page = .plan
    var liveHistory = false
    var starred: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "stars") ?? [])
    var error: String?
    var message: String?
    var guidance = UserDefaults.standard.object(forKey: "guidance") as? Bool ?? true
    var historyEnabled = UserDefaults.standard.bool(forKey: "rememberStreets")
    var unit = Measures(rawValue: UserDefaults.standard.string(forKey: "unit") ?? "metric") ?? .metric
    var demoUnit = Measures(rawValue: UserDefaults.standard.string(forKey: "demoUnit") ?? "imperial") ?? .imperial
    var places: [Place] = []
    var savedPlaces = LocalShelf.read("saved-places.json", as: [Place].self) ?? []
    var isSaved: Bool {
        guard let destination else { return false }
        return savedPlaces.contains { $0.point == destination.point }
    }
    var savedSongs = LocalShelf.read("starred.json", as: [Song].self) ?? []
    var choruses = LocalShelf.read("choruses.json", as: [String: Double].self) ?? [:]
    var searching = false
    var routing = false
    var searchMessage: String?
    var destination: Place?
    var previewStart: Place?
    var alternative: Journey?
    var alternativeMessage: String?
    var locationMessage: String?
    var offRoute = false
    var lastTripStart = Date()
    var demoBook = StreetBook(plays: StreetBook.samples())
    var realBook = StreetBook(plays: LocalShelf.read("streets.json", as: [StreetPlay].self) ?? [])
    let library = MusicLibrary()
    let live = LiveTravel()

    @ObservationIgnored let player = Playback()
    @ObservationIgnored let narrator = AVSpeechSynthesizer()
    @ObservationIgnored var tracker = TraceTracker()
    @ObservationIgnored var lastTick = Date()
    @ObservationIgnored var lastSave = Date.distantPast
    @ObservationIgnored var lastHistoryFix: CLLocation?
    @ObservationIgnored var lastCue = -1
    @ObservationIgnored var lastRequest = Date.distantPast
    @ObservationIgnored var toastTask: Task<Void, Never>?
    @ObservationIgnored var routeTask: Task<Void, Never>?
    @ObservationIgnored var wantsResume = false
    @ObservationIgnored var backgrounded = false
    @ObservationIgnored var resumeLocation = false
    @ObservationIgnored var historyDirty = false
    @ObservationIgnored var holdSimulation = false
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored var mapCheck: (() -> String)?
    #endif

    init() {
        player.onFinish = { [weak self] in self?.finishedPlaying() }
        player.onError = { [weak self] message in
            self?.playing = false
            self?.error = message
        }
        player.onPause = { [weak self] in self?.pause() }
        live.onLocation = { [weak self] fix in self?.updatePosition(fix) }
        live.onDenied = { [weak self] in
            self?.locationMessage = "Location unavailable"
            self?.offRoute = true
        }
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-visualCheck") { holdSimulation = true }
        #endif
    }

    var demo: Bool { page == .streets ? !liveHistory : trip.demo }
    var measure: Measures { demo ? demoUnit : unit }
    var history: [StreetPlay] { liveHistory ? realBook.plays : demoBook.plays }
    var selectedMemory: StreetPlay? { history.first(where: { $0.id == currentMemory }) }
    var rate: Double { trip.clockRate(usingClips: music.isSample) }
    var timeLeft: Double { max(0, trip.duration - elapsed) }
    var projecting: Bool { page == .trip || page == .plan }
    var song: Song { music.current }
    var routeTime: Double { page == .plan ? 0 : elapsed }
    var musicPosition: Double { music.offset * rate }
    var musicDuration: Double { song.duration * rate }
    var timeline: SongMap { forRoute(trip) }
    var activeCue: Cue {
        let now = trip.cueIndex(at: elapsed)
        if now > 0 && elapsed - trip.cues[now - 1].time < (trip.simulated ? rate * 0.7 : 0) {
            return trip.cues[now - 1]
        }
        return trip.cues[now]
    }
    var turnIsNow: Bool { activeCue.time - elapsed <= (rate == 10 ? 5 : 2) }
    var chorusTime: Double? { choruses[song.id] ?? song.refrain }
    var refrain: Bool {
        guard playing, !offRoute, locationMessage == nil, !player.waiting else { return false }
        return music.refrainMatches(after: activeCue.time - elapsed, rate: rate, overriding: chorusTime)
            || (turnIsNow && chorusTime.map { abs($0 - music.offset) < 0.85 } == true)
    }
    func setChorus(_ time: Double?) {
        choruses[song.id] = time
        guard LocalShelf.save(choruses, "choruses.json") else {
            error = "Couldn’t save the chorus timing."
            return
        }
        toast(time.map { "Chorus marked at " + Copy.clock($0 * rate) } ?? "Custom chorus cleared")
    }
    var arrivalClock: String {
        if trip.demo { return Copy.clock((17 * 60 + 20) + trip.duration / 60) }
        if trip.simulated && page == .trip {
            return lastTripStart.addingTimeInterval(trip.duration).formatted(date: .omitted, time: .shortened)
        }
        let date = page == .arrived ? lastTripStart : Date().addingTimeInterval(timeLeft)
        return date.formatted(date: .omitted, time: .shortened)
    }
    var speed: String {
        if trip.demo {
            if pausedTour { return "0" }
            let distance = trip.metresToTurn(at: elapsed)
            let factor = (distance / 105).clamped(0.32, 1)
            return measure.speed((8.1 + 0.77 * sin(elapsed / 24)) * factor)
        }
        guard let speed = live.recent?.speed, speed >= 0 else { return "—" }
        return measure.speed(speed)
    }

    func forRoute(_ item: Journey) -> SongMap {
        let pos = page == .trip && item.id == trip.id ? elapsed : 0
        return music.mapping(from: pos, until: item.duration, rate: item.clockRate(usingClips: music.isSample))
    }

    func toast(_ text: String) {
        toastTask?.cancel()
        message = text
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.7))
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }
    func resetCamera(_ wide: Bool = false) {
        overview = wide
        manual = false
        recenterID += 1
    }

    func chooseDemo(_ place: Int = 0) {
        stopRequests()
        live.stop()
        destination = nil
        previewStart = nil
        panel = nil
        choices = London.favourites[place.clamped(0, 2)]
        preview(choices[0])
    }

    func preview(_ item: Journey) {
        trip = item
        elapsed = 0
        page = .plan
        expanded = false
        resetCamera()
    }

    func browse() {
        stopRequests()
        live.stop()
        destination = nil
        previewStart = nil
        elapsed = 0
        choices = London.favourites[0]
        trip = choices[0]
        page = .places
        panel = nil
        expanded = false
        resetCamera()
    }

    func go(_ item: Journey) {
        if !item.simulated && live.recent == nil {
            live.request()
            error = "Wait for a fresh GPS fix, then start the trip. Plan your drive while parked."
            return
        }
        trip = item
        page = .trip
        panel = nil
        elapsed = 0
        expanded = false
        pausedTour = false
        staying = false
        songEnded = false
        lastCue = -1
        lastRequest = .distantPast
        tracker = TraceTracker()
        locationMessage = nil
        offRoute = false
        alternative = nil
        alternativeMessage = nil
        resetCamera()
        #if DEBUG && targetEnvironment(simulator)
        // Start the short arrival drive on GO, after Simulator has finished its first launch.
        if ProcessInfo.processInfo.arguments.contains("-nearArrival"), item.id == London.home.id {
            elapsed = item.duration - 8
            music.select(3)
            music.offset = 3
            guidance = false
        }
        #endif
        markChange()
        if !playing { play() }
        lastTripStart = Date()
        lastTick = lastTripStart
        if !item.simulated { live.request() }
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func finishTrip() {
        stopRequests()
        saveHistory()
        live.stop()
        lastHistoryFix = nil
        UIApplication.shared.isIdleTimerDisabled = false
        narrator.stopSpeaking(at: .immediate)
        player.releaseSession()
        locationMessage = nil
        offRoute = false
        playing = false
        staying = false
        pausedTour = false
        songEnded = false
        music.offset = 0
        browse()
    }
    func arrive() {
        elapsed = trip.duration
        page = .arrived
        panel = nil
        expanded = false
        staying = false
        songEnded = false
        if trip.simulated {
            lastTripStart = lastTripStart.addingTimeInterval(trip.duration)
        } else {
            lastTripStart = Date()
        }
        stopRequests()
        saveHistory()
        live.stop()
        narrator.stopSpeaking(at: .immediate)
        lastHistoryFix = nil
        resetCamera()
        UIApplication.shared.isIdleTimerDisabled = false
    }
    func stay() {
        staying = true
        if !playing { play() }
    }
    func tick(_ now: Date) {
        let dt = now.timeIntervalSince(lastTick).clamped(0.0, 0.45)
        lastTick = now
        if backgrounded || holdSimulation { return }
        if playing { player.setSpeaking(guidance && page == .trip && narrator.isSpeaking) }
        if playing, let time = player.sampleTime(duration: song.duration), time.isFinite {
            music.offset = time
        }
        if page != .trip { return }
        if trip.simulated {
            guard !pausedTour else { return }
            let previous = elapsed
            elapsed = min(trip.duration, elapsed + dt * rate)
            if playing, player.active == song.id, !player.waiting {
                demoBook.recordDemo(trip, song: song, from: previous, to: elapsed)
            }
            if elapsed >= trip.duration { arrive(); return }
        } else {
            if live.recent == nil && !offRoute { locationMessage = "Waiting for GPS" }
            if historyDirty && now.timeIntervalSince(lastSave) > 20 { saveHistory() }
        }
        announceIfNeeded()
    }
    func toggleTour() {
        guard page == .trip, trip.simulated else { return }
        if pausedTour {
            pausedTour = false
            lastTick = Date()
            if wantsResume { play() }
        } else {
            wantsResume = playing
            pause()
            pausedTour = true
        }
    }
    func background() {
        backgrounded = true
        if page == .trip && trip.simulated && !pausedTour { toggleTour() }
        else if playing { pause() }
        narrator.stopSpeaking(at: .immediate)
        saveHistory()
        resumeLocation = live.requested
        if resumeLocation { live.stop() }
        UIApplication.shared.isIdleTimerDisabled = false
    }
    func foreground() {
        backgrounded = false
        lastTick = Date()
        if (!trip.simulated && (page == .trip || page == .plan)) || (panel == .search && resumeLocation) { live.request() }
        resumeLocation = false
        UIApplication.shared.isIdleTimerDisabled = page == .trip
    }

    func announceIfNeeded() {
        guard guidance, !offRoute, locationMessage == nil else { return }
        let cue = trip.cue(at: elapsed)
        let idx = trip.cueIndex(at: elapsed)
        guard lastCue != idx, cue.time - elapsed <= (rate == 10 ? 44 : 11) else { return }
        lastCue = idx
        let text: String
        if let instruction = cue.instruction { text = instruction }
        else if cue.move == .finish { text = "Nearly there. \(trip.title) is just ahead." }
        else if refrain { text = "\(cue.move.phrase) at the chorus, onto \(cue.next)." }
        else { text = "\(cue.move.phrase) onto \(cue.next)." }
        let line = AVSpeechUtterance(string: text)
        if trip.demo { line.voice = AVSpeechSynthesisVoice(language: "en-GB") }
        line.rate = AVSpeechUtteranceDefaultSpeechRate
        if narrator.isSpeaking { narrator.stopSpeaking(at: .immediate) }
        player.setSpeaking(true)
        narrator.speak(line)
    }

    func muteToggle() {
        guidance.toggle()
        UserDefaults.standard.set(guidance, forKey: "guidance")
        if !guidance {
            narrator.stopSpeaking(at: .immediate)
            player.setSpeaking(false)
        }
        toast(guidance ? "Voice guidance on" : "Voice guidance off")
    }
}
