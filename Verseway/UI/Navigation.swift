import SwiftUI

struct InstructionBanner: View {
    @Bindable var d: Drive
    var compact: Bool
    var body: some View {
        let cue = d.activeCue
        let highlighted = d.turnIsNow
        let next = d.trip.cues.first(where: { $0.time > cue.time + 0.01 })
        let distance = d.measure.distance(d.trip.metresToTurn(at: d.elapsed))
        let gap: CGFloat = compact ? 8 : 12
        let back = highlighted ? d.song.deep : Color(uiColor: UIColor(rgb: 0x19191B))
        Button { d.panel = .route } label: {
            VStack(alignment: .leading, spacing: compact ? 6 : 9) {
                if let warning = d.locationMessage {
                    HStack(spacing: 14) {
                        Image(systemName: "location.slash.fill").font(.title2)
                        VStack(alignment: .leading) {
                            Text(warning).font(.title3.bold())
                            Text(d.offRoute ? "Tap for route options" : "Check your current position")
                                .font(.subheadline)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                } else {
                    HStack(spacing: gap) {
                        Image(systemName: cue.move.symbol)
                            .font(.system(size: compact ? 32 : 41, weight: .bold))
                            .frame(width: compact ? 42 : 56)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(highlighted ? "Now" : distance)
                                .font(.system(size: compact ? 29 : 35, weight: .bold))
                                .tracking(-0.9).monospacedDigit().lineLimit(1)
                            Text(cue.next).font(.system(size: compact ? 18 : 21, weight: .semibold))
                                .tracking(-0.3).lineLimit(d.trip.demo ? 1 : 2).minimumScaleFactor(0.72)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if d.refrain || next != nil || !d.demo {
                        HStack(spacing: 7) {
                            if d.refrain {
                                Label("at the chorus", systemImage: "music.note")
                                    .padding(.horizontal, 11).frame(height: compact ? 23 : 28)
                                    .background(.white.opacity(0.18), in: Capsule())
                                    .accessibilityIdentifier("refrain")
                            }
                            if let next {
                                HStack(spacing: 6) {
                                    Text("then")
                                    Image(systemName: next.move.symbol)
                                }.padding(.horizontal, 11).frame(height: compact ? 23 : 28)
                                    .background(.white.opacity(0.18), in: Capsule())
                            }
                            if !d.demo {
                                Spacer()
                                Text("Route preview").font(.caption)
                            }
                        }.font(.system(size: compact ? 13 : 14, weight: .semibold))
                    }
                }
            }.padding(.horizontal, compact ? 13 : 17).padding(.vertical, compact ? 10 : 13)
                .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                .background(back).inkSurface(compact ? 22 : 28)
        }.buttonStyle(Press(scale: 0.99)).accessibilityIdentifier("instruction")
            .animation(.easeInOut(duration: 0.16), value: highlighted)
    }
}

struct SpeedBadge: View {
    @Bindable var d: Drive
    var body: some View {
        HStack(spacing: 9) {
            VStack(spacing: -2) {
                Text(d.speed).font(.system(size: 25, weight: .bold)).monospacedDigit()
                Text(d.measure.speedUnit).font(.system(size: 12)).foregroundStyle(.secondary)
            }.frame(minWidth: 33)
            if d.trip.demo {
                Text(d.measure == .metric ? "32" : "20")
                    .font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundStyle(.black)
                    .frame(width: 40, height: 40).background(.white, in: Circle())
                    .overlay(Circle().strokeBorder(Color.stopRed, lineWidth: 4))
                    .accessibilityLabel("Simulated limit")
            }
        }.padding(9).floatSurface(20)
    }
}

struct PlaybackControls: View {
    @Bindable var d: Drive
    var large = false
    var previous = true
    var white = false
    var compact = false
    var body: some View {
        let size: CGFloat = large ? 30 : (compact ? 19 : 22)
        let spacing: CGFloat = large ? 40 : (compact ? -4 : 0)
        HStack(spacing: spacing) {
            if previous {
                ControlIcon(symbol: "backward.fill", label: "Previous song", tint: white ? .white : .primary, size: size) { d.skip(-1) }
                    .accessibilityIdentifier("previous")
            }
            ControlIcon(symbol: d.playing ? "pause.fill" : "play.fill",
                        label: d.playing ? "Pause music" : "Play music", tint: white ? .white : .primary,
                        size: large ? 35 : size + 1) { d.playPause() }
                .accessibilityIdentifier("toggle")
            ControlIcon(symbol: "forward.fill", label: "Next song", tint: white ? .white : .primary, size: size) { d.skip(1) }
                .accessibilityIdentifier("next")
        }
    }
}

struct MiniNowPlaying: View {
    @Bindable var d: Drive
    var body: some View {
        HStack(spacing: 2) {
            SongTitle(d: d, size: 47, compact: true)
            PlaybackControls(d: d, previous: false)
        }.padding(10).padding(.trailing, 4).floatSurface(30)
    }
}

struct SongTitle: View {
    @Bindable var d: Drive
    var size: CGFloat
    var compact = false
    var body: some View {
        Button { d.expand() } label: {
            HStack(spacing: compact ? 9 : 12) {
                Artwork(song: d.song, size: size)
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.song.title).font(.headline).minimumScaleFactor(0.8)
                    Text(d.song.artist).font(.subheadline).foregroundStyle(.secondary)
                }.lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }.buttonStyle(Press()).accessibilityIdentifier("expand")
            .accessibilityLabel("\(d.song.title) by \(d.song.artist). Show player")
    }
}

struct TimelineBar: View {
    @Bindable var d: Drive
    var white = false
    var seekable = false
    @State private var dragging: Double?
    var body: some View {
        let duration = max(0.001, d.song.duration)
        let value = (dragging ?? (d.music.offset / duration)).clamped(0, 1)
        let mark = (d.activeCue.time - d.elapsed + d.musicPosition) / d.musicDuration
        let thickness: CGFloat = dragging == nil ? 6 : 9
        let bar = GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(white ? .white.opacity(0.28) : Color.ash).frame(height: thickness)
                Capsule().fill(white ? .white : d.song.color)
                    .frame(width: max(0, g.size.width * value), height: thickness)
                if !white && d.page == .trip && mark > value && mark > 0.035 && mark < 0.965 && !d.offRoute {
                    Image(systemName: d.activeCue.move.symbol)
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.primary).frame(width: 22, height: 22)
                        .background(.background, in: Circle())
                        .overlay(Circle().stroke(d.song.color, lineWidth: 1.7))
                        .offset(x: g.size.width * mark - 11)
                        .accessibilityHidden(true)
                }
            }.frame(height: thickness).frame(maxHeight: .infinity)
        }.frame(height: seekable ? 29 : 18)
        if seekable {
            bar.contentShape(Rectangle())
                .overlay(GeometryReader { g in
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                            dragging = (v.location.x / max(1, g.size.width)).clamped(0, 1)
                        }.onEnded { _ in
                            if let dragging { d.seek(to: dragging * duration) }
                            dragging = nil
                        })
                })
                .accessibilityElement(children: .ignore).accessibilityLabel("Song position")
                .accessibilityValue(Copy.clock(d.musicPosition))
                .accessibilityAdjustableAction { direction in d.seek(to: d.music.offset + (direction == .increment ? 5 : -5)) }
        } else { bar.accessibilityHidden(true) }
    }
}

struct TripPlayer: View {
    @Bindable var d: Drive
    let compact: Bool
    var end: () -> Void
    var body: some View {
        VStack(spacing: compact ? 3 : 6) {
            HStack(spacing: 0) {
                SongTitle(d: d, size: compact ? 46 : 54, compact: compact)
                PlaybackControls(d: d, compact: compact)
            }
            TimelineBar(d: d)
            HStack(spacing: 5) {
                metric(d.arrivalClock, "arrival")
                metric("\(Copy.minutes(d.timeLeft))", "min")
                metric("\(d.timeline.count)", d.timeline.count == 1 ? "song" : "songs")
                Button(action: end) {
                    Text("End").font(.headline).foregroundStyle(.white)
                        .frame(width: compact ? 78 : 86, height: compact ? 46 : 51)
                        .background(Color.stopRed, in: Capsule())
                }.buttonStyle(Press()).accessibilityIdentifier("endTrip")
            }
        }
        .padding(.horizontal, compact ? 13 : 16).padding(.bottom, compact ? 13 : 15).padding(.top, 21)
        .floatSurface(30).grabber()
        .simultaneousGesture(DragGesture(minimumDistance: 21).onEnded { v in
            if v.translation.height < -30 { d.expand() }
        })
    }
    func metric(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: compact ? 21 : 24, weight: .bold)).tracking(-0.7)
                .lineLimit(1).minimumScaleFactor(0.62).monospacedDigit().contentTransition(.numericText())
            Text(name).font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

struct Arrival: View {
    @Bindable var d: Drive
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 2) {
                Text(d.trip.previewOrigin != nil ? "Preview complete" : d.trip.title == "Home" ? "You are home" : "You’ve arrived")
                    .font(.title.bold()).tracking(-0.8)
                Text("\(d.trip.address.isEmpty ? d.trip.title : d.trip.address), \(d.arrivalClock)")
                    .font(.body).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack(spacing: 13) {
                Artwork(song: d.song, size: 57)
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.song.title).font(.headline)
                    Text(d.songEnded ? "Song finished" : Copy.remaining(d.musicDuration - d.musicPosition))
                        .font(.subheadline).foregroundStyle(.secondary)
                }.lineLimit(1)
                Spacer()
                Image(systemName: "waveform").foregroundStyle(d.song.color).font(.title2.weight(.bold))
                    .symbolEffect(.variableColor.iterative, isActive: d.playing)
            }
            .padding(11).background(.quaternary, in: RoundedRectangle(cornerRadius: 18))
            if !d.songEnded && (!d.staying || !d.playing) {
                CapsuleAction(name: d.staying ? "Resume song" : "Stay until the song ends") { d.stay() }
                    .accessibilityIdentifier("stay")
            }
            CapsuleAction(name: d.songEnded ? "Done" : "Stop the music", tint: .ash, text: .primary) { d.finishTrip() }
                .accessibilityIdentifier("stopMusic")
        }.padding(17).floatSurface(30)
    }
}
