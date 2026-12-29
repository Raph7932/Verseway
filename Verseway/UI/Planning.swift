import SwiftUI

struct Favourites: View {
    @Bindable var d: Drive
    var compact: Bool
    var body: some View {
        VStack(spacing: 9) {
            VStack(alignment: .leading, spacing: compact ? 9 : 14) {
                Button { d.panel = .search } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").fontWeight(.semibold)
                        Text("Search Maps")
                        Spacer()
                        Image(systemName: "location.fill").font(.subheadline)
                    }
                    .font(.body).foregroundStyle(.secondary).padding(.horizontal, 15)
                    .frame(minHeight: 46).background(.quaternary, in: Capsule())
                }.buttonStyle(Press()).accessibilityIdentifier("search")
                Text("Favourites").font(.title3.weight(.bold)).padding(.leading, 4)
                VStack(spacing: 0) {
                    ForEach(London.favourites.indices, id: \.self) { n in
                        let route = London.favourites[n][0]
                        Button { d.chooseDemo(n) } label: {
                            HStack(spacing: 12) {
                                PlaceSymbol(n: n, size: compact ? 38 : 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(route.title).font(.headline)
                                    Text(route.address).font(.subheadline).foregroundStyle(.secondary)
                                }.lineLimit(1)
                                Spacer(minLength: 0)
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(Copy.songs(d.forRoute(route).count)).font(.headline)
                                    Text("\(Copy.minutes(route.duration)) min").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }.padding(.horizontal, 12).padding(.vertical, compact ? 8 : 10)
                                .contentShape(Rectangle())
                        }.buttonStyle(Press()).accessibilityIdentifier("fav\(n)")
                        if n < 2 { Divider().padding(.leading, 69) }
                    }
                }.background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 19))
            }.padding(15).floatSurface(29)
            MiniNowPlaying(d: d)
        }
    }
}

struct PlaceSymbol: View {
    let n: Int
    let size: CGFloat
    var body: some View {
        let symbol = ["house.fill", "briefcase.fill", "cup.and.saucer.fill"][n]
        let color = [Color(uiColor: UIColor(rgb: 0x2FACE0)), Color.brown, .orange][n]
        Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white).frame(width: size, height: size).background(color, in: Circle())
            .accessibilityHidden(true)
    }
}

struct PlanCard: View {
    @Bindable var d: Drive
    var compact: Bool
    @State private var saving = false
    @State private var label = ""
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 9) {
            HStack(alignment: .top, spacing: 2) {
                Button { d.panel = .search } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 7) {
                            Text(d.trip.title).font(.system(size: compact ? 24 : 28, weight: .bold)).tracking(-0.8)
                                .lineLimit(1).minimumScaleFactor(0.75)
                            Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 4) {
                            Text("From").foregroundStyle(.secondary)
                            Text(d.trip.demo ? "Chelsea Bridge" : d.trip.previewOrigin ?? "My Location")
                                .foregroundStyle(Color.roadBlue)
                        }.font(.subheadline).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(Press()).accessibilityIdentifier("changeDestination")
                if !d.trip.demo {
                    ControlIcon(symbol: d.isSaved ? "bookmark.fill" : "bookmark",
                                label: d.isSaved ? "View saved places" : "Save destination", tint: .rose) {
                        if d.isSaved { d.panel = .search }
                        else { label = d.trip.title; saving = true }
                    }
                }
                ControlIcon(symbol: "map.fill", label: "Trip details and song endings", tint: .roadBlue) { d.panel = .route }
                    .accessibilityIdentifier("routeDetails")
                DismissButton(label: "Close directions") { d.browse() }
                    .accessibilityIdentifier("closePlan").padding(.trailing, -5).padding(.top, -4)
            }
            .padding(.leading, 2).padding(.bottom, compact ? 1 : 5)
            ForEach(d.choices) { route in
                RouteOffer(d: d, route: route, compact: compact || d.choices.count > 2)
            }
            Button { d.panel = .music } label: {
                HStack(spacing: 11) {
                    Artwork(song: d.song, size: compact ? 40 : 46)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Music for the drive").foregroundStyle(.secondary).font(.subheadline)
                        Text(d.playlist).font(.headline)
                    }.lineLimit(1)
                    Spacer(minLength: 3)
                    Text("Change").font(.body.weight(.semibold)).foregroundStyle(Color.rose)
                }.contentShape(Rectangle()).padding(.horizontal, 3).padding(.top, compact ? 1 : 4)
            }.buttonStyle(Press()).accessibilityIdentifier("music")
        }.padding(.horizontal, compact ? 13 : 16).padding(.top, compact ? 13 : 17)
            .padding(.bottom, compact ? 12 : 15).floatSurface(31)
            .alert("Save destination", isPresented: $saving) {
                TextField("Home, Work or a name", text: $label)
                Button("Save") { d.savePlace(label) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Store this address on this device. Find it again in Search Maps.")
            }
    }
}

struct RouteOffer: View {
    @Bindable var d: Drive
    let route: Journey
    var compact: Bool
    var body: some View {
        let plan = d.forRoute(route)
        let current = d.trip.id == route.id
        HStack(spacing: 4) {
            Button { d.preview(route) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Copy.songs(plan.count)).font(.system(size: compact ? 23 : 28, weight: .bold))
                        .tracking(-0.7).lineLimit(1)
                    Text("\(Copy.minutes(route.duration)) min, \(d.measure.distance(route.metres)), \(route.label)")
                        .font(compact ? .footnote : .subheadline).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    CoverStack(entries: plan.slices, size: compact ? 23 : 30)
                        .padding(.top, compact ? 5 : 8).padding(.leading, 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(Press()).accessibilityIdentifier(route.id + "-preview")
                .accessibilityAddTraits(current ? .isSelected : [])
            Button { d.go(route) } label: {
                Text(route.previewOrigin == nil ? "GO" : "Play").font(.system(size: compact ? 20 : 23, weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(current ? .white : Color(uiColor: UIColor(rgb: 0x149B47)))
                    .frame(width: compact ? 56 : 66, height: compact ? 56 : 66)
                    .background(current ? Color.go : Color.go.opacity(0.16),
                                in: RoundedRectangle(cornerRadius: compact ? 17 : 21, style: .continuous))
            }
            .buttonStyle(Press()).accessibilityLabel("\(route.previewOrigin == nil ? "Go" : "Play preview"), \(Copy.songs(plan.count)), \(route.label)")
            .accessibilityIdentifier(route.id + "-go")
        }
        .padding(.vertical, compact ? 9 : 12).padding(.horizontal, compact ? 12 : 15)
        .background(Color(uiColor: .systemBackground).opacity(current ? 0.97 : 0.78),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(.primary.opacity(0.045), lineWidth: 1).allowsHitTesting(false))
    }
}

struct StreetCard: View {
    @Bindable var d: Drive
    var body: some View {
        let list = d.history
        let n = Set(list.map(\.street)).count
        let k = Set(list.map(\.song.id)).count
        VStack(spacing: 0) {
            if let play = d.selectedMemory {
                HStack(spacing: 12) {
                    Artwork(song: play.song, size: 63)
                    Button { d.panel = .streets } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(play.street).font(.title3.bold())
                            Text(play.song.title).font(.body)
                            Text("\(play.count) \(play.count == 1 ? "play" : "plays") · \(play.last.formatted(.relative(presentation: .named)))")
                                .foregroundStyle(.secondary).font(.subheadline)
                        }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(Press())
                    let active = d.playing && play.song.id == d.song.id
                    Button { d.listen(play) } label: {
                        Image(systemName: active ? "pause.fill" : "play.fill")
                            .font(.title2.bold()).foregroundStyle(.white).frame(width: 52, height: 52)
                            .background(Color.rose, in: Circle())
                    }.buttonStyle(Press()).accessibilityLabel(active ? "Pause memory" : "Play memory")
                        .accessibilityIdentifier("recall")
                }
            } else {
                HStack {
                    Button { d.panel = .streets } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("My streets").font(.system(size: 26, weight: .bold)).tracking(-0.7)
                            Text(list.isEmpty ? "Open your street list" : "\(n) streets, \(Copy.songs(k))")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(Press()).accessibilityIdentifier("myStreets")
                    DismissButton(label: "Close My streets") { d.closeStreets() }
                }
            }
        }.padding(.horizontal, 16).padding(.vertical, 15).floatSurface(28)
    }
}
