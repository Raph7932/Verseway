import SwiftUI
import MediaPlayer
import UniformTypeIdentifiers

struct MusicChoice: View {
    @Bindable var d: Drive
    @State private var importing = false
    @State private var pendingRemoval: Song?
    var body: some View {
        let lib = d.library
        List {
            Section {
                mix(Song.drive, name: "Drive home")
                mix(Song.afterDark, name: "After dark")
                let stars = (d.savedSongs + Song.drive + lib.files + d.music.songs).reduce(into: [Song]()) { items, track in
                    if d.starred.contains(track.id), !items.contains(where: { $0.id == track.id }) { items.append(track) }
                }
                if !stars.isEmpty { mix(stars, name: "Favourites") }
            } header: { Text("Your mixes") }
            footer: {
                Text("The London drive plays short original recordings on a 10× clock. Choosing your own music switches it to real time. Queues repeat to cover the trip.")
            }
            Section {
                if lib.all.items.isEmpty && lib.collections.isEmpty {
                    Button {
                        Task { await lib.request() }
                    } label: {
                        Label("Choose library music", systemImage: "music.note.list")
                    }.disabled(lib.loading)
                } else {
                    if !lib.all.items.isEmpty { list(lib.all) }
                    ForEach(lib.collections) { list($0) }
                }
                if lib.loading { ProgressView("Loading music…") }
                if let issue = lib.problem { Text(issue).foregroundStyle(.secondary).font(.footnote) }
            } header: { Text("Music library") }
            footer: { Text("Play songs saved to your device’s music library. Some tracks require an active Apple Music subscription and a connection.") }
            Section {
                Button { importing = true } label: { Label("Import from Files", systemImage: "folder.badge.plus") }
                    .disabled(lib.loading)
                if !lib.files.isEmpty {
                    mix(lib.files, name: "Imported songs")
                    ForEach(Array(lib.files.enumerated()), id: \.element.id) { index, song in
                        Button { d.load(lib.files, name: "Imported songs", starting: index) } label: {
                            HStack {
                                Artwork(song: song, size: 39)
                                VStack(alignment: .leading) {
                                    Text(song.title).font(.body.weight(.medium))
                                    Text(song.artist).font(.subheadline).foregroundStyle(.secondary)
                                }.lineLimit(1)
                                Spacer()
                                Text(Copy.clock(song.duration)).font(.footnote).foregroundStyle(.secondary)
                            }.foregroundStyle(.primary)
                        }.swipeActions { Button("Remove", role: .destructive) { pendingRemoval = song } }
                    }
                }
            } header: { Text("Local audio") }
            footer: { Text("Imports a private copy into Verseway. Swiping an imported song to remove it leaves the original in Files.") }
        }
        .navigationTitle("Music for the drive")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                Task {
                    let songs = await lib.add(urls)
                    if !songs.isEmpty, songs.count == urls.count {
                        d.load(songs, name: songs.count > 1 ? "Imported songs" : songs[0].title)
                    }
                }
            case .failure(let error): lib.problem = error.localizedDescription
            }
        }
        .confirmationDialog("Remove this app’s copy?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            if let song = pendingRemoval {
                Button("Remove \(song.title)", role: .destructive) {
                    do {
                        try lib.remove(song)
                        d.savedSongs.removeAll { $0.id == song.id }
                        d.choruses[song.id] = nil
                        LocalShelf.save(d.choruses, "choruses.json")
                        d.starred.remove(song.id)
                        UserDefaults.standard.set(Array(d.starred), forKey: "stars")
                        LocalShelf.save(d.savedSongs, "starred.json")
                        if d.music.songs.contains(song) {
                            d.pause()
                            d.music.load(Song.drive)
                            d.playlist = "Drive home"
                        }
                        for entry in (d.demoBook.plays + d.realBook.plays) where entry.song.id == song.id { d.removeMemory(entry) }
                    } catch { lib.problem = error.localizedDescription }
                    pendingRemoval = nil
                }
            }
        } message: { Text("This also removes its street memories in Verseway.") }
    }

    func mix(_ songs: [Song], name: String) -> some View {
        Button { d.load(songs, name: name) } label: {
            HStack(spacing: 12) {
                if let first = songs.first { Artwork(song: first, size: 48) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.headline).foregroundStyle(.primary)
                    Text(Copy.songs(songs.count)).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                if d.playlist == name { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Color.rose) }
            }
        }.buttonStyle(Press())
    }

    func list(_ source: MusicList) -> some View {
        NavigationLink { LibraryDetail(d: d, source: source) } label: {
            HStack {
                Image(systemName: "music.note.list").foregroundStyle(Color.rose).frame(width: 34)
                Text(source.title)
                Spacer()
                Text("\(source.items.count)").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

struct LibraryDetail: View {
    @Bindable var d: Drive
    let source: MusicList
    @State private var query = ""
    var body: some View {
        let indices = source.items.indices.filter { i in
            guard !query.isEmpty else { return true }
            let item = source.items[i]
            return (item.title ?? "").localizedCaseInsensitiveContains(query) ||
                (item.artist ?? "").localizedCaseInsensitiveContains(query)
        }
        List {
            Button { d.load(source.tracks(), name: source.title) } label: {
                Label("Use this playlist", systemImage: "play.circle.fill").font(.headline)
            }
            ForEach(indices, id: \.self) { n in
                let song = source.items[n]
                Button { d.load(source.tracks(starting: n), name: source.title) } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(song.title ?? "Untitled").font(.body.weight(.medium))
                            Text(song.artist ?? "Music library").font(.subheadline).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        Spacer()
                        if song.playbackDuration.isFinite {
                            Text(Copy.clock(song.playbackDuration)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }.foregroundStyle(.primary)
                }
            }
        }.navigationTitle(source.title).searchable(text: $query, prompt: "Songs or artists")
    }
}
