import SwiftUI
import CoreLocation
import MapKit
import MediaPlayer
import UniformTypeIdentifiers

struct Panels: View {
    @Bindable var d: Drive
    let panel: Panel
    var body: some View {
        NavigationStack {
            Group {
                switch panel {
                case .music: MusicChoice(d: d)
                case .settings: Preferences(d: d)
                case .search: SearchPlaces(d: d)
                case .queue:
                    ScrollView { BigPlayer(d: d, compact: false, standalone: true) }
                        .background(d.song.deep.ignoresSafeArea()).toolbar(.hidden, for: .navigationBar)
                case .route: RouteDetails(d: d)
                case .streets: StreetList(d: d)
                case .marker:
                    if let item = d.currentPreview {
                        ScrollView {
                            VStack(spacing: 7) {
                                Artwork(song: item.song, size: 81).shadow(color: .black.opacity(0.11), radius: 6, y: 3)
                                Text(item.song.title).font(.title2.bold()).lineLimit(2)
                                Text(item.song.artist).foregroundStyle(.secondary).lineLimit(1)
                                Label(item.endpoint(on: d.trip, units: d.measure), systemImage: "mappin.circle.fill")
                                    .font(.subheadline.weight(.semibold)).padding(.vertical, 4)
                                    .accessibilityIdentifier("endpoint")
                                CapsuleAction(name: "Play from here") {
                                    d.panel = nil
                                    if d.music.songs.indices.contains(item.index), d.music.songs[item.index] == item.song {
                                        d.selectSong(item.index)
                                    }
                                }.padding(.top, 5)
                            }.multilineTextAlignment(.center).padding(.horizontal, 22).padding(.bottom, 12)
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { d.panel = nil } label: {
                        Image(systemName: "xmark").font(.body.weight(.semibold))
                    }.accessibilityLabel("Close").accessibilityIdentifier("closePanel")
                }
            }
        }
        .alert("Verseway", isPresented: Binding(get: { d.error != nil }, set: { if !$0 { d.error = nil } })) {
            Button("OK") { d.error = nil }
        } message: { Text(d.error ?? "") }
    }
}

struct SearchPlaces: View {
    @Bindable var d: Drive
    @State private var query = ""
    @State private var selected: Place?
    @State private var confirm = false
    @State private var choosingStart = false
    @State private var start: Place?
    @State private var awaitingFix = false
    @State private var pendingDestination: Place?

    init(d: Drive) {
        self.d = d
        _start = State(initialValue: d.previewStart)
    }

    var body: some View {
        List {
            if choosingStart {
                Section {
                    Button { useCurrentLocation() } label: {
                        Label("Start from my location", systemImage: "location.fill").foregroundStyle(Color.roadBlue)
                    }
                    Button("Cancel start selection") {
                        pendingDestination = nil
                        choosingStart = false
                        query = ""
                    }.accessibilityIdentifier("cancelStart")
                } footer: {
                    Text("Search above for a starting point, or pick a place below. A preview from a chosen place uses Apple Maps without following your location.")
                }
            } else {
                Section {
                    Button { chooseStart() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: start == nil ? "location.fill" : "circle.circle.fill")
                                .frame(width: 24).foregroundStyle(Color.roadBlue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("From").font(.caption).foregroundStyle(.secondary)
                                Text(start?.title ?? "My location").font(.headline).foregroundStyle(.primary).lineLimit(1)
                            }
                            Spacer()
                            Text("Change").font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(d.routing)
                    .accessibilityLabel("Change starting point, " + (start?.title ?? "My location"))
                    .accessibilityIdentifier("chooseStart")
                    if start != nil {
                        Button("Use my location instead") { useCurrentLocation() }.disabled(d.routing)
                    }
                } footer: {
                    if start != nil { Text("Pick a destination to play a route preview. No GPS or street recording.") }
                }
            }
            if d.routing || d.searching || d.searchMessage != nil || (d.live.issue != nil && start == nil) || awaitingFix {
                Section {
                    if d.routing || d.searching {
                        HStack { ProgressView(); Text(d.routing ? "Getting routes…" : "Searching…") }
                    }
                    if let issue = d.searchMessage { Text(issue).font(.subheadline).foregroundStyle(.secondary) }
                    if let issue = d.live.issue, start == nil, issue != d.searchMessage {
                        Text(issue).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if awaitingFix, let selected, d.live.requested && !d.routing {
                        if d.live.recent == nil {
                            if d.live.issue == nil { HStack { ProgressView(); Text("Waiting for GPS") } }
                            Button("Choose a start without GPS") { chooseStart(then: selected) }
                        } else {
                            Button("Route to \(selected.title)") {
                                awaitingFix = false
                                d.planLive(to: selected)
                            }
                        }
                    }
                }
            }
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Section(choosingStart ? "Starting point" : "Map results") {
                    ForEach(d.places) { place in placeRow(place, saved: false) }
                }
            } else {
                if !d.savedPlaces.isEmpty {
                    Section("Saved places") {
                        ForEach(d.savedPlaces) { place in
                            placeRow(place, saved: true)
                                .swipeActions { Button("Remove", role: .destructive) { d.removePlace(place) } }
                        }
                    }
                }
                if choosingStart {
                    Section("Example starting points") {
                        placeRow(.townHall, saved: false)
                        placeRow(.operaHouse, saved: false)
                    }
                } else if let start {
                    Section("Example destination") {
                        placeRow(start.point == Place.operaHouse.point ? .townHall : .operaHouse, saved: false)
                    }
                } else {
                    demoSection
                    Section {
                        Button { d.planLive(to: .operaHouse, from: .townHall) } label: {
                            Label("Preview Sydney Opera House", systemImage: "play.circle.fill")
                                .foregroundStyle(Color.roadBlue)
                        }.accessibilityIdentifier("sydneyPreview").disabled(d.routing)
                    } header: { Text("Try Apple Maps") }
                    footer: { Text("Preview routes from Sydney Town Hall without sharing your location. Internet required.") }
                    Section {
                        Button { d.live.request() } label: {
                            Label(d.live.recent == nil ? "Search near my location" : "Using your current location", systemImage: "location.fill")
                                .foregroundStyle(Color.roadBlue)
                        }
                        if !awaitingFix && d.live.requested && d.live.recent == nil && d.live.issue == nil {
                            HStack { ProgressView(); Text("Waiting for a GPS fix") }
                        }
                    } header: { Text("Your trip") }
                    footer: { Text("Type an address above. Searches and driving routes use Apple Maps. Plan while parked.") }
                }
                Section {
                    NavigationLink { Preferences(d: d) } label: { Label("Settings", systemImage: "gearshape") }
                }
            }
        }
        .navigationTitle(choosingStart ? "Start from" : "Where to?")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: choosingStart ? "Search for a starting point" : "Search Maps")
        .task(id: query) {
            if !d.routing { await d.find(query, near: choosingStart ? nil : start) }
        }
        .onChange(of: d.live.location?.timestamp) { _, _ in
            if awaitingFix, let selected, !d.routing, d.live.recent != nil, !choosingStart, start == nil {
                awaitingFix = false
                d.planLive(to: selected)
            }
        }
        .onDisappear { d.closeSearch() }
        .confirmationDialog("Plan a trip to \(selected?.title ?? "this destination")?", isPresented: $confirm,
                            titleVisibility: .visible) {
            Button("Get routes from my location") {
                guard let selected else { return }
                awaitingFix = d.live.recent == nil
                d.planLive(to: selected)
            }
            Button("Preview from another place") { chooseStart(then: selected) }
            Button("Cancel", role: .cancel) { selected = nil }
        } message: {
            Text("Verseway is a foreground music companion. Use Maps for navigation and set up the trip while parked.")
        }
    }

    var demoSection: some View {
        Section {
            ForEach(London.favourites.indices, id: \.self) { i in
                let item = London.favourites[i][0]
                Button { d.chooseDemo(i) } label: {
                    HStack(spacing: 10) {
                        PlaceSymbol(n: i, size: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).font(.headline)
                            Text(item.address).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Copy.songs(d.forRoute(item).count)).font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .foregroundStyle(.primary)
                }.buttonStyle(.plain)
            }
        } header: { Text("London demo") }
        footer: { Text("Try the offline drive without sharing your location. The built-in music runs on a 10× route clock.") }
    }

    func placeRow(_ place: Place, saved: Bool) -> some View {
        Button { pick(place) } label: {
            HStack(spacing: 11) {
                Image(systemName: saved ? place.icon : "mappin.circle.fill").font(.title2)
                    .foregroundStyle(saved ? Color.roadBlue : Color.rose).frame(width: 33)
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                    if !place.address.isEmpty { Text(place.address).font(.subheadline).foregroundStyle(.secondary) }
                }.lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .foregroundStyle(.primary)
        }.buttonStyle(.plain).disabled(d.routing).accessibilityIdentifier("place-" + place.title)
    }

    func chooseStart(then place: Place? = nil) {
        choosingStart = true
        pendingDestination = place
        selected = nil
        awaitingFix = false
        if d.trip.simulated { d.live.stop() }
        query = ""
        d.searchMessage = nil
    }

    func useCurrentLocation() {
        start = nil
        choosingStart = false
        query = ""
        awaitingFix = false
        if let pending = pendingDestination {
            pendingDestination = nil
            selected = pending
            confirm = true
        }
    }

    func pick(_ place: Place) {
        awaitingFix = false
        if choosingStart {
            choosingStart = false
            start = place
            query = ""
            if let pending = pendingDestination {
                pendingDestination = nil
                d.planLive(to: pending, from: place)
            }
        } else if let start {
            d.planLive(to: place, from: start)
        } else {
            selected = place
            confirm = true
        }
    }
}

struct Preferences: View {
    @Bindable var d: Drive
    @State private var clear = false
    var body: some View {
        Form {
            Section("Trip display") {
                Picker("Distances", selection: Binding(get: { d.unit }, set: { d.setUnits($0, demo: false) })) {
                    Text("Kilometres").tag(Measures.metric)
                    Text("Miles").tag(Measures.imperial)
                }
                Picker("London demo", selection: Binding(get: { d.demoUnit }, set: { d.setUnits($0, demo: true) })) {
                    Text("Kilometres").tag(Measures.metric)
                    Text("Miles").tag(Measures.imperial)
                }
                Toggle("Spoken directions", isOn: Binding(get: { d.guidance }, set: { _ in d.muteToggle() }))
            }
            Section {
                Toggle("Remember my streets", isOn: Binding(get: { d.historyEnabled }, set: { d.enableHistory($0) }))
                if !d.realBook.plays.isEmpty {
                    Button("Clear my street history", role: .destructive) { clear = true }
                }
            } header: { Text("Location and music") }
            footer: {
                Text("When enabled, Apple resolves nearby street names. Verseway saves the music, time and short GPS traces on this device only. Turning this off stops new records. You can clear past records separately.")
            }
            Section("About") {
                LabeledContent("Verseway", value: "1.0")
                Text("Use the demo while stationary. Live travel needs a GPS-capable device, location access and a network connection. Routes and track counts are estimates. The app pauses in the background.")
                Text("The demo uses an illustrated London map and short original instrumentals. Left on Rose has a marked chorus. To tag a song, pause it at the chorus and choose Mark chorus here in the player menu. Live instructions always follow GPS.")
            }.font(.subheadline)
        }
        .navigationTitle("Settings")
        .confirmationDialog("Remove your saved street and song history from this device?", isPresented: $clear) {
            Button("Clear my street history", role: .destructive) { d.clearStreets(demo: false) }
        }
    }
}

struct RouteDetails: View {
    @Bindable var d: Drive
    var body: some View {
        List {
            Section {
                LabeledContent("Destination", value: d.trip.title)
                LabeledContent("Remaining", value: "\(Copy.minutes(d.timeLeft)) min · \(Copy.songs(d.timeline.count))")
                if let origin = d.trip.previewOrigin {
                    LabeledContent("Preview from", value: origin)
                }
                if let destination = d.destination, !d.trip.simulated {
                    Button { d.live.openDirections(destination) } label: { Label("Open in Apple Maps", systemImage: "arrow.up.right.square") }
                    if d.page == .trip {
                        Button { d.askForAlternative(replace: true) } label: {
                            Label(d.routing ? "Updating…" : "Recalculate from here", systemImage: "arrow.clockwise")
                        }.disabled(d.routing)
                    }
                }
                if d.page == .trip {
                    Button { d.panel = nil; d.resetCamera(!d.overview) } label: {
                        Label(d.overview ? "Follow car" : "Show full route", systemImage: "map")
                    }
                }
            } footer: {
                if d.trip.previewOrigin != nil {
                    Text("This preview follows a route from a place you chose. It does not use GPS or record street history.")
                } else {
                    Text(d.trip.demo ? "This is a simulated drive. The roads and speed display are for the demo." :
                        "Use a dedicated navigation app for driving. The route here is an estimate with no traffic refresh or automatic rerouting. Switching apps pauses Verseway.")
                }
            }
            Section {
                ForEach(d.timeline.slices.prefix(12)) { item in
                    Button { d.marker(item, boundary: true) } label: {
                        HStack(spacing: 12) {
                            Artwork(song: item.song, size: 43)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.song.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                Text(item.endpoint(on: d.trip, units: d.measure)).font(.subheadline).foregroundStyle(.secondary)
                            }.lineLimit(2)
                        }.foregroundStyle(.primary)
                    }.accessibilityIdentifier("endpoint\(item.id)")
                }
            } header: {
                Text(d.timeline.count > 12 ? "Next 12 songs" : "Songs on the route")
            } footer: {
                Text("White dots show where songs are expected to end. Tap a dot or an album on the map to explore the route.")
            }
            Section("Directions") {
                ForEach(d.trip.cues.indices, id: \.self) { n in
                    let cue = d.trip.cues[n]
                    if cue.time >= d.elapsed {
                        HStack(spacing: 13) {
                            Image(systemName: cue.move.symbol).font(.title3.bold()).frame(width: 30)
                                .foregroundStyle(d.song.color)
                            VStack(alignment: .leading) {
                                Text(cue.instruction ?? (cue.move == .finish ? "Arrive at \(cue.next)" : "\(cue.move.phrase) · \(cue.next)"))
                                Text(d.measure.distance(max(0, cue.fraction - d.trip.fraction(at: d.elapsed)) * d.trip.metres))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section {
                NavigationLink { Preferences(d: d) } label: { Label("Settings", systemImage: "gearshape") }
            }
        }.navigationTitle("Trip details")
    }
}

struct StreetList: View {
    @Bindable var d: Drive
    @State private var query = ""
    @State private var clear = false
    var body: some View {
        let matching = d.history.filter {
            query.isEmpty || ($0.street + " " + $0.song.title + " " + $0.song.artist).localizedCaseInsensitiveContains(query)
        }
        List {
            Picker("Map", selection: Binding(get: { d.liveHistory }, set: { d.toggleBook($0) })) {
                Text("London demo").tag(false)
                Text("My trips").tag(true)
            }.pickerStyle(.segmented).listRowBackground(Color.clear)
            if d.liveHistory {
                Section {
                    NavigationLink { Preferences(d: d) } label: {
                        Label(d.historyEnabled ? "Street history is on" : "Set up street history", systemImage: "gearshape")
                    }
                }
            }
            if matching.isEmpty {
                ContentUnavailableView("No streets here", systemImage: "music.note.house",
                    description: Text(query.isEmpty ? "Your listening map will fill in as you travel." : "Search for a different street or song."))
            }
            ForEach(matching) { play in
                Button {
                    d.currentMemory = play.id
                    d.panel = nil
                    d.resetCamera()
                } label: {
                    HStack(spacing: 10) {
                        Artwork(song: play.song, size: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(play.street).font(.headline).foregroundStyle(.primary)
                            Text(play.song.title).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("×\(play.count)").font(.subheadline).foregroundStyle(.secondary)
                    }
                }.foregroundStyle(.primary).accessibilityIdentifier("memory-" + play.street)
                .swipeActions { Button("Forget", role: .destructive) { d.removeMemory(play) } }
            }
            if !d.history.isEmpty {
                Section {
                    Button(d.liveHistory ? "Clear my street history" : "Clear demo streets", role: .destructive) { clear = true }
                } footer: {
                    Text(d.liveHistory ? "Your saved trips stay on this device." : "These sample streets are fictional and reset when you reopen the app.")
                }
            }
        }.navigationTitle("My streets").searchable(text: $query, prompt: "Street, song or artist")
            .confirmationDialog("Clear this listening map?", isPresented: $clear) {
                Button("Clear map", role: .destructive) { d.clearStreets(demo: !d.liveHistory) }
            }
    }
}
