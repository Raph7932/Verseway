import SwiftUI
import CoreLocation
import MapKit

extension Drive {
    #if DEBUG && targetEnvironment(simulator)
    /// Strictly synthetic inputs. Only invoked in a clean CI simulator, never in device builds.
    func runSample() async {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let report = folder.appendingPathComponent("Probe.txt")
        var lines: [String] = []
        func result(_ detail: String) { lines.append(detail) }
        if let sample = Assets.file("River", "m4a") {
            let imported = await library.add([sample])
            if let first = imported.first {
                result("Imported audio duration: \(first.duration)")
                load([first], name: "Import test", autoplay: true)
                for _ in 0..<65 {
                    if music.offset > 1.15 { break }
                    try? await Task.sleep(for: .milliseconds(120))
                }
                result("AVAudioPlayer elapsed seconds: \(music.offset)")
                pause()
                load(Song.drive, name: "Drive home")
                try? library.remove(first)
                result("Temporary import removed: \(library.files.isEmpty)")
            } else { result("Local file import did not finish") }
        } else { result("Missing original audio") }
        let townHall = Place.townHall
        let opera = Place.operaHouse
        result("Injected position checks: " + positionProbe(from: townHall.point, to: opera.point))
        do {
            let matches = try await live.find("Sydney Opera House, Sydney NSW, Australia", near: townHall)
            result("MKLocalSearch public matches: \(matches.count)")
        } catch { result("MKLocalSearch unavailable: \(error.localizedDescription)") }
        do {
            let routes = try await live.routes(to: opera, from: townHall)
            choices = routes
            destination = opera
            previewStart = townHall
            preview(routes[0])
            result("MKDirections routes: \(routes.count), metres: \(Int(trip.metres)), cues: \(trip.cues.count)")
            result("Preview without location: \(trip.simulated && !trip.demo && !live.requested && live.location == nil)")
            try? await Task.sleep(for: .seconds(3.5))
            result("Route within controls: \(mapCheck?() ?? "unavailable")")
        } catch { result("MKDirections unavailable: \(error.localizedDescription)") }
        try? (lines.joined(separator: "\n") + "\n").write(to: report, atomically: true, encoding: .utf8)
    }

    /// Exercise the production location state machine using isolated public test coordinates.
    /// This path never starts CLLocationManager, stores history or requests an account.
    private func positionProbe(from source: Pin, to end: Pin) -> String {
        let middle = source.interpolate(end, 0.5)
        let outside = middle + Pin(4800, 5100)
        let route = Journey(id: "probe", title: "Test location", address: "", label: "Test",
            metres: source.map.distance(to: end.map), legs: [
                Leg(street: "Fixture", points: [source, middle, end], seconds: 600, move: .finish, next: "End")
            ])
        var checks: [String] = []
        defer {
            browse()
            tracker = TraceTracker()
            locationMessage = nil
            offRoute = false
        }
        func receive(_ p: Pin, accuracy: Double = 6) {
            let fix = CLLocation(coordinate: p.coordinate, altitude: 0, horizontalAccuracy: accuracy,
                                 verticalAccuracy: -1, timestamp: Date())
            live.location = fix
            updatePosition(fix)
        }
        trip = route
        page = .trip
        receive(middle)
        if abs(elapsed - 300) < 0.03 { checks.append("progress") }
        receive(end, accuracy: 250)
        if locationMessage != nil && page == .trip && abs(elapsed - 300) < 0.03 { checks.append("filtered") }
        receive(outside)
        receive(outside)
        if offRoute { checks.append("off-route") }
        receive(middle)
        if !offRoute && locationMessage == nil { checks.append("rejoined") }
        receive(end)
        if page == .trip { checks.append("confirming") }
        receive(end)
        if page == .arrived && !live.requested { checks.append("arrived") }
        return checks.joined(separator: ", ")
    }

    /// A deterministic walkthrough for recording the real native views on a clean simulator.
    func captureTour() async {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let signal = folder.appendingPathComponent("BeginCapture")
        let log = folder.appendingPathComponent("Cues.txt")
        var events: [String] = []
        func record(_ name: String) {
            let stamp = Date().timeIntervalSince1970
            events.append("\(stamp) \(name) \(song.id) \(music.offset) \(Int(elapsed))")
            try? events.joined(separator: "\n").write(to: log, atomically: true, encoding: .utf8)
        }
        do {
            guidance = false
            browse()
            try await Task.sleep(for: .seconds(1))
            record("ready")
            for _ in 0..<240 {
                if FileManager.default.fileExists(atPath: signal.path) { break }
                try await Task.sleep(for: .milliseconds(125))
            }
            record("places")
            try await Task.sleep(for: .seconds(2))
            chooseDemo()
            record("plan")
            try await Task.sleep(for: .seconds(3.8))
            go(London.home)
            record("play")
            try await Task.sleep(for: .seconds(15.7))
            skip(2)
            record("skip")
            try await Task.sleep(for: .seconds(2.8))
            expand()
            record("player")
            try await Task.sleep(for: .seconds(3.5))
            takeRoute(London.long)
            record("detour")
            try await Task.sleep(for: .seconds(3.6))
            resetCamera()
            try await Task.sleep(for: .seconds(2.4))
            // Jump ahead in the simulated drive so the recording also shows arrival and history.
            elapsed = 892
            selectSong(0)
            seek(to: 14.4)
            record("jump")
            try await Task.sleep(for: .seconds(3))
            stay()
            record("stay")
            try await Task.sleep(for: .seconds(5.1))
            if page == .arrived { finishTrip() }
            try await Task.sleep(for: .seconds(1.2))
            showStreets()
            record("streets")
            try await Task.sleep(for: .seconds(2.2))
            if let street = history.first(where: { $0.street == "King’s Road" }) {
                currentMemory = street.id
                try await Task.sleep(for: .seconds(1.5))
                listen(street)
                record("replay")
                try await Task.sleep(for: .seconds(3.75))
            }
            record("done")
        } catch { return }
    }
    #endif

    func markChange() {
        demoBook.markSongChange()
        realBook.markSongChange()
        lastHistoryFix = nil
    }

    func play() {
        if pausedTour { pausedTour = false; lastTick = Date() }
        if music.offset >= song.duration - 0.02 { music.offset = 0 }
        playing = true
        player.start(song, at: music.offset)
    }

    func pause() {
        playing = false
        player.releaseSession()
        demoBook.gap()
        realBook.gap()
        lastHistoryFix = nil
    }

    func playPause() {
        if playing { pause() } else { play() }
    }

    func skip(_ delta: Int, auto: Bool = false) {
        if page == .arrived { return }
        markChange()
        music.skip(delta, automatic: auto)
        play()
    }
    func finishedPlaying() {
        guard playing else { return }
        if page == .arrived {
            pause()
            songEnded = true
            music.offset = song.duration
            if staying {
                finishTrip()
                toast("Song finished")
            }
        } else if page == .streets {
            pause()
            music.offset = 0
        } else { skip(1, auto: true) }
    }

    func seek(to value: Double) {
        let t = value.clamped(0, max(0, song.duration - 0.1))
        music.offset = t
        if playing { player.seek(t) }
    }

    func selectSong(_ index: Int) {
        music.select(index)
        markChange()
        play()
    }

    func load(_ items: [Song], name: String, starting: Int = 0, autoplay: Bool = false) {
        guard items.contains(where: \.valid) else { error = "Choose a playlist with playable songs."; return }
        let resume = autoplay || playing || page == .trip
        pause()
        markChange()
        music.load(items, startingAt: starting)
        playlist = name
        panel = nil
        if resume { play() }
        if page == .plan { resetCamera() }
    }

    func toggleStar() {
        if starred.contains(song.id) {
            starred.remove(song.id)
            savedSongs.removeAll { $0.id == song.id }
        } else {
            starred.insert(song.id)
            savedSongs.insert(song, at: 0)
        }
        UserDefaults.standard.set(Array(starred), forKey: "stars")
        if !LocalShelf.save(savedSongs, "starred.json") { error = "Unable to save your favourites." }
    }
    func savePlace(_ name: String) {
        guard let destination, !trip.demo else { return }
        let newItem = destination.named(name)
        var updated = savedPlaces.filter { $0.point != newItem.point }
        if updated.contains(where: { $0.title.localizedCaseInsensitiveCompare(newItem.title) == .orderedSame }) {
            error = "There’s already a favourite with that name. Use a different name or remove the old favourite first."
            return
        }
        updated.insert(newItem, at: 0)
        guard LocalShelf.save(updated, "saved-places.json") else {
            error = "Couldn’t save this place on your device."
            return
        }
        savedPlaces = updated
        toast("Saved " + newItem.title)
    }
    func removePlace(_ place: Place) {
        let updated = savedPlaces.filter { $0.id != place.id }
        guard LocalShelf.save(updated, "saved-places.json") else {
            error = "Couldn’t update your saved places."
            return
        }
        savedPlaces = updated
    }

    func marker(_ item: Slice, boundary: Bool) {
        if page == .trip && !boundary { expand(); return }
        currentPreview = item
        panel = .marker
    }

    func expand() {
        if page == .trip {
            expanded = true
            if !trip.simulated { askForAlternative() }
        } else { panel = .queue }
    }

    func showStreets() {
        previousPage = page
        liveHistory = !trip.demo
        currentMemory = nil
        page = .streets
        if !trip.demo { live.stop() }
        resetCamera()
    }
    func closeStreets() {
        currentMemory = nil
        page = previousPage
        if !trip.simulated && page == .plan { live.request() }
        resetCamera()
    }
    func toggleBook(_ liveMode: Bool) {
        liveHistory = liveMode
        currentMemory = nil
        resetCamera()
    }
    func listen(_ memory: StreetPlay) {
        if memory.song.id == song.id { playPause(); return }
        if let i = music.songs.firstIndex(where: { $0.id == memory.song.id }) {
            selectSong(i)
        } else if memory.song.asset != nil {
            load(Song.drive, name: "Drive home", starting: memory.song.hue, autoplay: true)
        } else {
            load([memory.song], name: memory.street, autoplay: true)
        }
    }

    func enableHistory(_ value: Bool) {
        historyEnabled = value
        UserDefaults.standard.set(value, forKey: "rememberStreets")
        if !value {
            live.clearGeocode()
            lastHistoryFix = nil
            realBook.gap()
            saveHistory()
        }
    }
    func saveHistory() {
        guard historyDirty else { return }
        lastSave = Date()
        if LocalShelf.save(realBook.plays, "streets.json") { historyDirty = false }
        else { error = "The on-device street history could not be saved." }
    }

    func clearStreets(demo: Bool) {
        if demo { demoBook.erase(demo: true) }
        else {
            realBook.erase(demo: false)
            historyDirty = true
            saveHistory()
        }
        currentMemory = nil
        resetCamera()
    }
    func removeMemory(_ memory: StreetPlay) {
        if memory.demo { demoBook.forget(memory.id) }
        else {
            realBook.forget(memory.id)
            historyDirty = true
            saveHistory()
        }
        if memory.id == currentMemory { currentMemory = nil }
    }
    func setUnits(_ value: Measures, demo isDemo: Bool) {
        if isDemo { demoUnit = value } else { unit = value }
        UserDefaults.standard.set(value.rawValue, forKey: isDemo ? "demoUnit" : "unit")
    }

    func find(_ query: String, near origin: Place? = nil) async {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > 1 else {
            live.stopSearch()
            places = []
            searching = false
            searchMessage = nil
            return
        }
        searching = true
        searchMessage = nil
        do {
            try await Task.sleep(for: .milliseconds(390))
            try Task.checkCancellation()
            let results = try await live.find(clean, near: origin)
            try Task.checkCancellation()
            places = results
            if results.isEmpty { searchMessage = "No matching places. Add a suburb or city." }
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            places = []
            searchMessage = "No places found. Try a more specific address or check your connection."
        }
        searching = false
    }

    func planLive(to place: Place, from origin: Place? = nil) {
        guard !routing else { return }
        if origin == nil && live.recent == nil {
            live.request()
            searchMessage = live.issue
            return
        }
        searchMessage = nil
        routing = true
        routeTask?.cancel()
        routeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let routes = try await live.routes(to: place, from: origin)
                try Task.checkCancellation()
                choices = routes
                destination = place
                previewStart = origin
                if origin != nil { live.stop() }
                panel = nil
                preview(routes[0])
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                searchMessage = "Route unavailable. \(error.localizedDescription)"
            }
            routing = false
        }
    }
    func stopRequests() {
        routeTask?.cancel()
        routeTask = nil
        live.cancelRoute()
        live.stopSearch()
        routing = false
        searching = false
        alternative = nil
        alternativeMessage = nil
    }
    func closeSearch() {
        stopRequests()
        searchMessage = nil
        places = []
        if trip.simulated { live.stop() }
    }

    func updatePosition(_ fix: CLLocation) {
        guard page == .trip, !trip.simulated else { return }
        let p = Pin(fix.coordinate)
        let condition = tracker.accept(p, accuracy: fix.horizontalAccuracy, age: -fix.timestamp.timeIntervalSinceNow, on: trip)
        switch condition {
        case .outside:
            locationMessage = "Off route"
            offRoute = true
            lastHistoryFix = nil
            realBook.gap()
            narrator.stopSpeaking(at: .immediate)
        case .unreliable:
            if !offRoute { locationMessage = "Checking GPS" }
        case .arrived: arrive()
        case .progress(let progress):
            elapsed = progress
            offRoute = false
            locationMessage = nil
            guard historyEnabled, playing, !player.waiting, player.active == song.id, fix.horizontalAccuracy <= 35 else { return }
            live.updateStreet(fix)
            guard let roadName = live.roadName else { lastHistoryFix = nil; realBook.gap(); return }
            if let before = lastHistoryFix {
                let gap = before.distance(from: fix)
                if gap < 8 { return }
                if gap > 180 { realBook.gap() }
            }
            realBook.record(street: roadName, song: song, demo: false, points: [p])
            lastHistoryFix = fix
            historyDirty = true
        }
    }

    /// The demo may branch only before the turn. A live detour must start at a recent fix.
    var demoDetour: Bool {
        trip.id == London.home.id && elapsed < (trip.splitTime ?? 0) - 4
    }
    var longerRoute: Journey? { trip.demo ? (demoDetour ? London.long : nil) : alternative }
    var addedMinutes: Int {
        guard let longerRoute else { return 0 }
        return max(1, Copy.minutes(longerRoute.duration - (trip.demo ? trip.duration : timeLeft)))
    }
    var extraSongs: Int {
        guard let longerRoute else { return 0 }
        let from = trip.demo ? elapsed : 0
        return music.mapping(from: from, until: longerRoute.duration, rate: rate).count - timeline.count
    }
    func askForAlternative(replace: Bool = false) {
        guard !trip.simulated, let destination, !routing else { return }
        let elapsedSinceRequest = Date().timeIntervalSince(lastRequest)
        if !replace && elapsedSinceRequest < 20 {
            if alternative == nil {
                alternativeMessage = "Check again in \(max(1, Int(ceil(20 - elapsedSinceRequest)))) seconds."
            }
            return
        }
        lastRequest = Date()
        alternative = nil
        alternativeMessage = nil
        routing = true
        routeTask?.cancel()
        routeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let routes = try await live.routes(to: destination)
                try Task.checkCancellation()
                guard page == .trip else { routing = false; return }
                if replace {
                    takeRoute(routes[0])
                } else {
                    let stop = timeLeft
                    let target = max(60, song.duration * 0.8)
                    let metresLeft = trip.metres * (1 - trip.fraction(at: elapsed))
                    let options = routes.filter {
                        $0.duration > stop + 50 && $0.duration < stop + max(600, 2 * target) &&
                        $0.metres > metresLeft + 100
                    }
                    alternative = options.min {
                        abs($0.duration - stop - target) < abs($1.duration - stop - target)
                    }
                    if alternative == nil { alternativeMessage = "No longer route available from here." }
                }
            } catch {
                guard !Task.isCancelled else { return }
                alternativeMessage = "Couldn’t check routes. Try again when GPS and Maps are available."
                if replace { self.error = error.localizedDescription }
            }
            routing = false
        }
    }

    func takeRoute(_ newRoute: Journey) {
        if newRoute.demo {
            guard demoDetour, newRoute.id == London.long.id else {
                toast("You’ve passed the river turn")
                return
            }
        } else {
            guard let here = live.recent,
                  MKMapPoint(here.coordinate).distance(to: newRoute.start.map) < 100 else {
                alternative = nil
                alternativeMessage = "Your position changed. Check again from here."
                lastRequest = .distantPast
                return
            }
            elapsed = 0
            tracker = TraceTracker()
            offRoute = false
            locationMessage = nil
            lastCue = -1
        }
        trip = newRoute
        expanded = false
        panel = nil
        alternative = nil
        alternativeMessage = nil
        resetCamera(true)
        toast(newRoute.demo ? "River route · 2 min longer" : "Route updated")
    }
}
