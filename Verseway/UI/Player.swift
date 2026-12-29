import SwiftUI

struct BigPlayer: View {
    @Bindable var d: Drive
    var compact: Bool
    var standalone: Bool = false
    var body: some View {
        let now = d.song
        let tint = now.paint.scaled(now.hue == 1 ? 0.76 : 0.92)
        let top = Color(uiColor: tint)
        let bottom = Color(uiColor: now.paint.scaled(0.39))
        VStack(spacing: compact ? 6 : 12) {
            HStack(spacing: 12) {
                Button { collapse() } label: {
                    HStack(spacing: 12) {
                        Artwork(song: now, size: compact ? 64 : 84)
                            .shadow(color: .black.opacity(0.18), radius: 7, y: 4)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(now.title).font(.title3.bold()).minimumScaleFactor(0.78)
                            Text(now.artist).font(.body).opacity(0.82)
                        }.lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(Press()).accessibilityIdentifier("collapse")
                    .accessibilityLabel("Minimise player")
                HStack(spacing: -3) {
                    Button { d.toggleStar() } label: {
                        Image(systemName: d.starred.contains(now.id) ? "star.fill" : "star")
                            .frame(width: 34, height: 34).background(.white.opacity(0.18), in: Circle())
                            .frame(width: 41, height: 44)
                    }.accessibilityLabel(d.starred.contains(now.id) ? "Remove favourite" : "Favourite song")
                    Menu {
                        Button { d.setChorus(d.music.offset) } label: {
                            Label("Mark chorus here", systemImage: "music.note")
                        }
                        if d.choruses[now.id] != nil {
                            Button { d.setChorus(nil) } label: {
                                Label("Remove chorus mark", systemImage: "minus.circle")
                            }
                        }
                        Button { d.panel = .music } label: { Label("Change music", systemImage: "music.note.list") }
                        if !standalone {
                            Button { d.panel = .route } label: { Label("Trip details", systemImage: "map") }
                            Button { d.resetCamera(true); collapse() } label: { Label("See full route", systemImage: "arrow.up.left.and.arrow.down.right") }
                        }
                        Button { collapse() } label: { Label("Minimise", systemImage: "chevron.down") }
                    } label: {
                        Image(systemName: "ellipsis").fontWeight(.bold)
                            .frame(width: 34, height: 34).background(.white.opacity(0.18), in: Circle())
                            .frame(width: 41, height: 44)
                    }.accessibilityLabel("Player options")
                }
            }
            VStack(spacing: -2) {
                TimelineBar(d: d, white: true, seekable: true)
                HStack {
                    Text(Copy.clock(d.musicPosition))
                    Spacer()
                    if let mark = d.chorusTime {
                        Label("Chorus \(Copy.clock(mark * d.rate))", systemImage: "music.note")
                        Spacer()
                    }
                    Text("−" + Copy.clock(d.musicDuration - d.musicPosition))
                }.monospacedDigit().font(.caption).opacity(0.78)
            }
            PlaybackControls(d: d, large: true, white: true).padding(.vertical, compact ? 0 : 4)
            if !standalone { detour }
            HStack(spacing: 0) {
                Text("Continue Playing")
                    .font(.headline).lineLimit(1)
                Spacer()
                toggle("shuffle", label: "Shuffle", on: d.music.shuffled) { d.music.shuffle() }
                toggle(d.music.repeatOne ? "repeat.1" : "repeat", label: "Repeat song", on: d.music.repeatOne) {
                    d.music.repeatOne.toggle()
                }
            }.padding(.vertical, compact ? -4 : -2)
            let ahead = queue
            ForEach(ahead) { entry in
                Button { d.selectSong(entry.index) } label: {
                    HStack(spacing: 11) {
                        Artwork(song: entry.song, size: compact ? 38 : 45)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.song.title).font(.subheadline.bold())
                            Text(entry.song.artist).font(.footnote).opacity(0.78)
                        }.lineLimit(1).layoutPriority(2)
                        Spacer(minLength: 2)
                        if !standalone && entry.from < d.trip.duration {
                            Text(d.trip.cue(at: entry.from).street)
                                .font(.footnote).opacity(0.83).lineLimit(1).minimumScaleFactor(0.74)
                        } else {
                            Text(Copy.clock(entry.song.duration * d.rate)).font(.footnote).monospacedDigit().opacity(0.8)
                        }
                    }.contentShape(Rectangle())
                }.accessibilityIdentifier("queue\(entry.id)").buttonStyle(Press())
            }
            if standalone {
                Button("Choose music") { d.panel = .music }
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white.opacity(0.17), in: Capsule()).padding(.top, 8)
            }
        }.foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.top, 29).padding(.bottom, 20)
        .background(LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing))
        .inkSurface(standalone ? 0 : 30).grabber(.white)
        .overlay(alignment: .top) {
            Button(action: collapse) { Color.clear.frame(height: 28).contentShape(Rectangle()) }
                .accessibilityLabel("Close player")
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in
            if v.translation.height > 40 && abs(v.translation.width) < v.translation.height { collapse() }
        })
    }

    var queue: [Slice] {
        let n = standalone ? min(6, d.music.songs.count) : 2
        var list: [Slice] = []
        var time = d.elapsed + max(0, d.song.duration - d.music.offset) * d.rate
        for i in 1...n {
            let k = d.music.repeatOne ? d.music.index : (d.music.index + i) % d.music.songs.count
            let song = d.music.songs[k]
            let end = time + song.duration * d.rate
            list.append(Slice(id: i, index: k, song: song, from: time, to: end, secondsLeftAtEnd: 0))
            time = end
        }
        return list
    }

    @ViewBuilder var detour: some View {
        if let longer = d.longerRoute {
            Button { d.takeRoute(longer) } label: {
                HStack(spacing: 13) {
                    Image(systemName: "plus").font(.title3.bold()).foregroundStyle(Color.rose)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d.extraSongs == 1 ? "One more song" : "Take the long way")
                            .font(.headline).foregroundStyle(.black)
                        Text((longer.demo ? "Take the river road" : longer.label) + " · \(d.addedMinutes) min longer")
                            .font(.subheadline).foregroundStyle(.black.opacity(0.65))
                            .lineLimit(2).minimumScaleFactor(0.82)
                    }
                    Spacer(minLength: 1)
                }
                .padding(.vertical, compact ? 9 : 12).padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }.buttonStyle(Press()).accessibilityIdentifier("detour")
        } else if d.trip.simulated {
            Button { d.resetCamera(true); collapse() } label: {
                Label(d.trip.id == "river" ? "On the river route" : "Show route", systemImage: "map.fill")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 16))
            }
        } else {
            Button { d.askForAlternative() } label: {
                HStack {
                    if d.routing { ProgressView().tint(.white) } else { Image(systemName: "map.fill") }
                    Text(d.routing ? "Checking routes…" : d.alternativeMessage ?? "Check for a longer route")
                        .font(.footnote.bold()).multilineTextAlignment(.leading)
                    Spacer()
                }.padding(14).frame(maxWidth: .infinity)
                    .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 17))
            }.disabled(d.routing)
        }
    }

    func toggle(_ symbol: String, label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold))
                .frame(width: 34, height: 32).background(.white.opacity(on ? 0.26 : 0), in: RoundedRectangle(cornerRadius: 9))
                .opacity(on ? 1 : 0.8).frame(width: 43, height: 44)
        }.buttonStyle(Press()).accessibilityLabel(label).accessibilityValue(on ? "On" : "Off")
    }
    func collapse() { if standalone { d.panel = nil } else { d.expanded = false } }
}
