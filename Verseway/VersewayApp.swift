import SwiftUI
import Combine

@main
struct VersewayApp: App {
    @State private var drive = Drive()
    var body: some Scene {
        WindowGroup {
            Dashboard(d: drive).tint(.rose)
        }
    }
}

private struct TraySize: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct Dashboard: View {
    @Bindable var d: Drive
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.colorScheme) private var appearance
    @State private var trayHeight: CGFloat = 378
    @State private var endPrompt = false
    private let ticks = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { g in
            let size = g.size
            let safe = g.safeAreaInsets
            let side = (size.width >= 700 && size.width >= size.height * 0.88)
                || (size.width >= 540 && size.width > size.height * 1.22)
            let margin: CGFloat = side ? 14 : 10
            let width = side ? min(405, max(310, size.width * 0.415)) : min(size.width - margin * 2, 530)
            let compact = size.height < 680
            let height = min(trayHeight, trayLimit(size.height, side: side))
            let foot = max(6.0, 12 - safe.bottom * 0.25)
            let room = MapRoom(top: safe.top + (side ? 4 : (d.page == .trip ? (compact ? 100 : 133) : 50)),
                               bottom: safe.bottom + (side ? 4 : height + foot + 8),
                               leading: safe.leading + (side ? width + margin * 2 : 4), trailing: safe.trailing + 4)
            ZStack {
                Atlas(drive: d, room: room)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                if safe.top > 0 {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [appearance == .dark ? .black.opacity(0.58) : .white.opacity(0.66), .clear],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: safe.top + 16)
                        Spacer()
                    }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    if d.page == .trip {
                        InstructionBanner(d: d, compact: compact)
                            .frame(width: width)
                            .padding(.top, 5)
                            .padding(.leading, side ? margin : 0)
                            .frame(maxWidth: .infinity, alignment: side ? .leading : .center)
                        if !d.expanded {
                            navigationTools
                                .padding(.trailing, margin + 5)
                                .padding(.top, compact ? 7 : 12)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    } else {
                        topBar(side: side, inset: margin)
                    }
                    Spacer(minLength: 0)
                }
                VStack(spacing: 9) {
                    Spacer(minLength: 0)
                    mapButtons(side: side, compact: compact)
                    if let text = d.message {
                        Text(text).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                            .padding(.horizontal, 16).padding(.vertical, 11)
                            .floatSurface(22).transition(.opacity.combined(with: .move(edge: .bottom)))
                            .accessibilityLabel(text)
                    }
                }
                .padding(.horizontal, margin + 5)
                .padding(.leading, side ? width + margin : 0)
                .padding(.bottom, side ? 18 : height + foot + 6)
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    ViewThatFits(in: .vertical) {
                        deck(compact: compact).fixedSize(horizontal: false, vertical: true)
                        ScrollView(.vertical, showsIndicators: false) { deck(compact: true) }
                            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                    .frame(width: width)
                    .frame(maxHeight: nil)
                    .background(GeometryReader { q in Color.clear.preference(key: TraySize.self, value: q.size.height) })
                    .onPreferenceChange(TraySize.self) { value in if value > 20 { trayHeight = value } }
                    .padding(.bottom, side ? 10 : foot)
                    .frame(maxHeight: trayLimit(size.height, side: side) + (side ? 10 : foot), alignment: .bottom)
                    .padding(.leading, side ? margin : 0)
                    .frame(maxWidth: .infinity, alignment: side ? .leading : .center)
                }
                .allowsHitTesting(true)
            }
            .frame(width: size.width, height: size.height)
            .animation(reduce ? nil : .snappy(duration: 0.32), value: d.page)
            .animation(reduce ? nil : .snappy(duration: 0.36), value: d.expanded)
            .animation(reduce ? nil : .snappy(duration: 0.27), value: d.message)
            .animation(reduce ? nil : .easeInOut(duration: 0.22), value: d.manual)
            .animation(reduce ? nil : .snappy(duration: 0.23), value: d.currentMemory)
        }
        .ignoresSafeArea(.keyboard)
        .onReceive(ticks) { d.tick($0) }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            if ProcessInfo.processInfo.arguments.contains("-demoCapture") {
                await d.captureTour()
            } else if ProcessInfo.processInfo.arguments.contains("-sampleTrip") {
                await d.runSample()
            }
        }
        #endif
        .onChange(of: scene) { _, new in
            if new == .background { d.background() }
            else if new == .active { d.foreground() }
        }
        .sheet(item: $d.panel) { panel in
            Panels(d: d, panel: panel)
                .presentationDetents(panel == .marker ? [.height(325)] : [.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
                .presentationBackground(Color(uiColor: .systemGroupedBackground).opacity(0.94))
                .tint(.rose)
        }
        .alert("Verseway", isPresented: Binding(get: { d.error != nil && d.panel == nil }, set: { if !$0 { d.error = nil } })) {
            Button("OK") { d.error = nil }
        } message: { Text(d.error ?? "") }
        .confirmationDialog("End this trip?", isPresented: $endPrompt, titleVisibility: .visible) {
            Button("End trip", role: .destructive) { d.finishTrip() }
            Button("Keep going", role: .cancel) {}
        }
    }

    func trayLimit(_ available: CGFloat, side: Bool) -> CGFloat {
        let overhead: CGFloat
        if d.page == .trip {
            overhead = (available < 680 ? 101 : 136) + (side ? 26 : (d.expanded ? 34 : 110))
        } else {
            overhead = side ? 75 : min(230, max(175, available * 0.35))
        }
        return max(124, available - overhead)
    }

    @ViewBuilder func deck(compact: Bool) -> some View {
        switch d.page {
        case .places: Favourites(d: d, compact: compact)
        case .plan: PlanCard(d: d, compact: compact)
        case .trip:
            if d.expanded {
                BigPlayer(d: d, compact: compact).transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                TripPlayer(d: d, compact: compact, end: { endPrompt = true })
            }
        case .arrived: Arrival(d: d)
        case .streets: StreetCard(d: d)
        }
    }

    @ViewBuilder func topBar(side: Bool, inset: CGFloat) -> some View {
        HStack(alignment: .top) {
            if d.page == .streets {
                Button { d.closeStreets() } label: {
                    Label("Back", systemImage: "chevron.left").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 15).frame(height: 44).floatSurface(23)
                }.buttonStyle(Press()).accessibilityIdentifier("backFromStreets")
            } else if d.page != .arrived {
                Button { d.panel = .search } label: {
                    HStack(spacing: 7) {
                        Image(systemName: d.demo ? "car.fill" : d.trip.simulated ? "play.fill" : "location.fill")
                            .foregroundStyle(d.demo ? Color.rose : Color.roadBlue)
                        Text(d.demo ? (d.rate == 10 ? "London demo · 10×" : "London demo") :
                            d.trip.simulated ? "Route preview · \(Int(d.rate))×" : "My location")
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                    }.font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 41)
                        .floatSurface(24)
                }.buttonStyle(Press()).accessibilityLabel("Find a destination").accessibilityIdentifier("places")
            }
            Spacer()
            if d.page != .arrived {
                VStack(spacing: 0) {
                    if d.page == .streets {
                        ControlIcon(symbol: "list.bullet", label: "Street list", tint: .rose) { d.panel = .streets }
                        Divider().frame(width: 28)
                        ControlIcon(symbol: "location.fill", label: "Centre street map", tint: .roadBlue) { d.resetCamera() }
                    } else {
                        ControlIcon(symbol: "music.note", label: "My streets", tint: .rose, size: 21) { d.showStreets() }
                            .accessibilityIdentifier("history")
                        Divider().frame(width: 28)
                        ControlIcon(symbol: "location.fill", label: "Use my location", tint: .roadBlue) {
                            if d.manual { d.resetCamera() } else { d.panel = .search }
                        }
                    }
                }.floatSurface(23)
            }
        }.padding(.horizontal, inset + 5).padding(.top, 7)
    }

    var navigationTools: some View {
        VStack(spacing: 0) {
            ControlIcon(symbol: "point.topleft.down.to.point.bottomright.curvepath",
                        label: d.overview ? "Follow car" : "Route overview",
                        tint: d.overview ? .roadBlue : .primary) { d.resetCamera(!d.overview) }
                .accessibilityIdentifier("overview")
            Divider().frame(width: 28)
            ControlIcon(symbol: d.guidance ? "speaker.wave.2.fill" : "speaker.slash.fill",
                        label: d.guidance ? "Mute directions" : "Unmute directions") { d.muteToggle() }
        }.floatSurface(23)
    }

    @ViewBuilder func mapButtons(side: Bool, compact: Bool) -> some View {
        if d.page == .trip && !d.expanded {
            VStack(alignment: .trailing, spacing: 12) {
                HStack(alignment: .bottom) {
                    if d.manual || d.overview {
                        Button { d.resetCamera() } label: {
                            Label("Re-centre", systemImage: "location.fill")
                                .font(.subheadline.bold()).foregroundStyle(Color.roadBlue)
                                .padding(.horizontal, 14).frame(height: 44).floatSurface(22)
                        }.buttonStyle(Press()).accessibilityIdentifier("recenter")
                    } else if !d.offRoute && d.trip.previewOrigin == nil {
                        SpeedBadge(d: d)
                    }
                    Spacer(minLength: 6)
                    if d.trip.simulated {
                        Button { d.toggleTour() } label: {
                            HStack(spacing: 5) {
                                Image(systemName: d.pausedTour ? "play.fill" : "pause.fill")
                                    .font(.system(size: 10, weight: .bold)).foregroundStyle(Color.rose)
                                Text(d.pausedTour ? "Resume" : "\(d.trip.demo ? "Demo" : "Preview") \(Int(d.rate))×")
                                    .font(.caption.weight(.semibold))
                            }.padding(.horizontal, 12).frame(height: 37).floatSurface(19)
                        }.buttonStyle(Press()).accessibilityLabel(d.pausedTour ? "Resume preview" : "Pause preview")
                    } else {
                        ControlIcon(symbol: "map.fill", label: "Route options", tint: .roadBlue) { d.panel = .route }
                            .floatSurface(24)
                    }
                }
            }
        } else if d.manual && !d.expanded {
            HStack {
                Button { d.resetCamera() } label: {
                    Label("Re-centre", systemImage: "location.fill").font(.subheadline.bold())
                        .foregroundStyle(Color.roadBlue).padding(.horizontal, 15).frame(height: 44).floatSurface(22)
                }.buttonStyle(Press()).accessibilityIdentifier("recenter")
                Spacer()
            }
        } else if d.page == .places {
            HStack {
                Spacer()
                ControlIcon(symbol: "gearshape.fill", label: "Settings") { d.panel = .settings }.floatSurface(24)
            }
        }
    }
}
