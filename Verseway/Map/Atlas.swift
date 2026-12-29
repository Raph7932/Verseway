import SwiftUI
import MapKit

struct MapRoom: Equatable {
    var top: CGFloat
    var bottom: CGFloat
    var leading: CGFloat
    var trailing: CGFloat

    func rect(in bounds: CGRect) -> CGRect {
        CGRect(x: leading, y: top, width: max(110, bounds.width - leading - trailing),
               height: max(90, bounds.height - top - bottom))
    }
}

struct Atlas: UIViewRepresentable {
    let drive: Drive
    let room: MapRoom
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var theme
    func makeUIView(context: Context) -> AtlasView { AtlasView() }
    func updateUIView(_ view: AtlasView, context: Context) {
        view.configure(drive, room: room, reduced: reduced, dark: theme == .dark)
    }
    static func dismantleUIView(_ view: AtlasView, coordinator: ()) { view.detach() }
}

struct Lens {
    var focus = Pin.zero
    var anchor = Pin.zero
    var scale = 1.0
    var bearing = 0.0
    func project(_ pin: Pin) -> CGPoint {
        let p = (pin - focus).rotated(by: -bearing) * scale + anchor
        return CGPoint(x: p.x, y: p.y)
    }
    func world(_ point: CGPoint) -> Pin {
        focus + (Pin(point.x, point.y) - anchor).rotated(by: bearing) * (1 / scale)
    }
    static func fit(_ points: [Pin], in frame: CGRect, padding: Double, minSpan: Double = 200) -> Self {
        let xs = points.map(\.x), ys = points.map(\.y)
        let left = xs.min() ?? 0, right = xs.max() ?? 0, top = ys.min() ?? 0, bottom = ys.max() ?? 0
        let scale = min(max(65, frame.width - padding * 2) / max(minSpan, right - left),
                        max(50, frame.height - padding * 2) / max(minSpan, bottom - top))
        return Lens(focus: Pin((left + right) / 2, (top + bottom) / 2),
                    anchor: Pin(frame.midX, frame.midY + 7), scale: scale)
    }
}

@MainActor final class AtlasView: UIView, MKMapViewDelegate, UIGestureRecognizerDelegate {
    private var apple: MKMapView?
    private var glass = RouteInk()
    private weak var drive: Drive?
    private var room = MapRoom(top: 0, bottom: 0, leading: 0, trailing: 0)
    private var key = ""
    private var liveKey = ""
    private var reduced = false
    private var free = false
    private var target = Lens()
    private var link: CADisplayLink?
    private var previousFrame: CFTimeInterval?
    private var lastBounds: CGRect = .zero
    private var lastLiveFocus: Pin?
    private var lastRoom: MapRoom?
    private var settling: Task<Void, Never>?
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(zoom(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(picked(_:)))
    private lazy var doubleTap = UITapGestureRecognizer(target: self, action: #selector(closer(_:)))

    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor(rgb: 0xF3F0E8)
        clipsToBounds = true
        addSubview(glass)
        glass.backgroundColor = .clear
        glass.isOpaque = false
        glass.isUserInteractionEnabled = false
        glass.isAccessibilityElement = false
        for recognizer in [pan, pinch, tap, doubleTap] {
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }
        doubleTap.numberOfTapsRequired = 2
        tap.require(toFail: doubleTap)
        tap.cancelsTouchesInView = false
    }
    required init?(coder: NSCoder) { fatalError("No storyboard") }
    func detach() { settling?.cancel(); link?.invalidate(); link = nil; apple?.delegate = nil }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { link?.invalidate(); link = nil }
    }

    func configure(_ d: Drive, room: MapRoom, reduced: Bool, dark: Bool) {
        drive = d
        #if DEBUG && targetEnvironment(simulator)
        d.mapCheck = { [weak self] in self?.routeFitReport() ?? "Map unavailable" }
        #endif
        self.room = room
        self.reduced = reduced
        if !d.demo && apple == nil {
            let map = MKMapView(frame: bounds)
            map.isPitchEnabled = false
            map.isRotateEnabled = false
            map.showsCompass = false
            map.showsScale = false
            map.showsUserLocation = false
            map.insetsLayoutMarginsFromSafeArea = false
            let config = MKStandardMapConfiguration(elevationStyle: .flat)
            config.pointOfInterestFilter = .excludingAll
            map.preferredConfiguration = config
            map.delegate = self
            insertSubview(map, at: 0)
            apple = map
            glass.apple = map
            liveKey = ""
        } else if d.demo, let map = apple {
            settling?.cancel()
            map.delegate = nil
            map.removeFromSuperview()
            apple = nil
            glass.apple = nil
        }
        pan.isEnabled = d.demo
        pinch.isEnabled = d.demo
        doubleTap.isEnabled = d.demo
        glass.dark = dark
        glass.drive = d
        // Read the observed inputs here so UIKit is invalidated on a model tick or a queue change.
        glass.page = d.page
        glass.route = d.trip
        glass.time = d.routeTime
        glass.segments = d.projecting ? d.timeline.slices : []
        glass.memories = d.page == .streets ? d.history : []
        glass.selectedID = d.currentMemory
        glass.following = d.page == .trip && !d.manual && !d.overview
        glass.actual = !d.trip.simulated && d.page == .trip ? d.live.location.map { Pin($0.coordinate) } : nil
        glass.outside = d.offRoute
        let newKey = "\(d.page)-\(d.trip.id)-\(d.recenterID)-\(d.overview)-\(d.demo)-\(d.currentMemory?.uuidString ?? "")"
        if newKey != key {
            free = false
            key = newKey
        }
        free = d.manual
        if bounds.width > 0 { positionMap() }
        glass.setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        apple?.frame = bounds
        if lastBounds != bounds {
            liveKey = ""
            lastBounds = bounds
            positionMap()
        }
    }

    private func positionMap() {
        guard let d = drive, bounds.width > 0 else { return }
        let frame = room.rect(in: bounds)
        glass.room = frame
        if let apple {
            let margins = UIEdgeInsets(top: max(0, room.top - 4), left: max(0, room.leading),
                                       bottom: max(0, room.bottom - 4), right: max(0, room.trailing))
            if apple.layoutMargins != margins { apple.layoutMargins = margins }
            guard !free else { return }
            let points = d.page == .streets ? (d.selectedMemory?.points ?? glass.memories.flatMap(\.points)) : d.trip.line.vertices
            guard let first = points.first else { return }
            let current = glass.actual ?? d.trip.position(at: d.routeTime)
            let tracking = glass.following || d.page == .arrived
            if liveKey == key, lastRoom == room {
                guard tracking, (lastLiveFocus?.map.distance(to: current.map) ?? 100) > 14 else { return }
            }
            let old = !liveKey.isEmpty
            liveKey = key
            lastRoom = room
            lastLiveFocus = current
            var targetRect = MKMapRect(x: first.x, y: first.y, width: 1, height: 1)
            if tracking {
                let length = MKMapPointsPerMeterAtLatitude(current.coordinate.latitude) * (d.page == .trip ? 620 : 340)
                targetRect = MKMapRect(x: current.x - length / 2, y: current.y - length / 2, width: length, height: length)
            } else {
                for pt in points { targetRect = targetRect.union(MKMapRect(x: pt.x, y: pt.y, width: 2, height: 2)) }
                let side = MKMapPointsPerMeterAtLatitude(first.coordinate.latitude) * 200
                targetRect = targetRect.insetBy(dx: -max(0, side - targetRect.width) / 2, dy: -max(0, side - targetRect.height) / 2)
            }
            let padding = min(46, min(frame.height, frame.width) * 0.16)
            // MapKit already accounts for layout margins. Only add room for the pins here.
            let edge = UIEdgeInsets(top: padding + 8, left: padding, bottom: padding, right: padding)
            let safeBox = frame.insetBy(dx: padding, dy: padding).offsetBy(dx: 0, dy: 4)
            let animate = old && !reduced
            settling?.cancel()
            apple.setVisibleMapRect(targetRect, edgePadding: edge, animated: animate)
            if !tracking && safeBox.width > 0 && safeBox.height > 0 {
                let target = targetRect
                settling = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(animate ? 730 : 160))
                    for _ in 0..<3 {
                        guard !Task.isCancelled, let self, !self.free,
                              self.adjustProjection(target, into: safeBox) else { return }
                        try? await Task.sleep(for: .milliseconds(180))
                    }
                }
            }
            return
        }
        guard !free else { return }
        let route = d.trip
        switch d.page {
        case .places:
            target = Lens(focus: Pin(1970, 1540), anchor: Pin(frame.midX, frame.midY), scale: max(0.30, frame.width / 1340))
        case .streets:
            if let memory = d.selectedMemory {
                target = .fit(memory.points, in: frame, padding: min(65, frame.height * 0.15), minSpan: 560)
            } else {
                target = Lens(focus: Pin(922, 1090), anchor: Pin(frame.midX, frame.midY),
                              scale: min(frame.width / 1560, frame.height / 1400))
            }
        case .arrived:
            target = Lens(focus: route.finish, anchor: Pin(frame.midX, frame.midY + 15),
                          scale: min(1.8, max(0.82, frame.width / 490)), bearing: route.line.heading(at: 1))
        case .trip where !d.overview:
            let f = route.fraction(at: d.elapsed)
            let scale = (frame.width / 495).clamped(0.52, 1.55)
            let anchor = Pin(frame.midX, frame.minY + frame.height * 0.69)
            target = Lens(focus: route.position(at: d.elapsed), anchor: anchor, scale: scale,
                          bearing: route.line.heading(at: f, window: 0.009))
        default:
            target = .fit(route.line.vertices, in: frame, padding: min(52, frame.height * 0.16))
        }
        if glass.lens.anchor == .zero || reduced || window == nil {
            glass.lens = target
            glass.setNeedsDisplay()
        } else if link == nil {
            previousFrame = nil
            let display = CADisplayLink(target: self, selector: #selector(frameTick(_:)))
            display.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 60)
            display.add(to: .main, forMode: .common)
            link = display
        }
    }

    /// Correct for the effective camera centre on different iPad layouts and OS versions.
    /// MapKit stays flat and north-up, so the distance ratio can be measured on the map itself.
    private func adjustProjection(_ rect: MKMapRect, into frame: CGRect) -> Bool {
        guard let map = apple, map.window != nil else { return false }
        let mid = Pin(rect.midX, rect.midY)
        let p = glass.screen(mid)
        let right = glass.screen(Pin(rect.maxX, rect.midY))
        let bottom = glass.screen(Pin(rect.midX, rect.maxY))
        let w = abs(right.x - p.x) * 2
        let h = abs(bottom.y - p.y) * 2
        let ratio = max(w / frame.width, h / frame.height)
        guard ratio.isFinite, ratio > 0, p.x.isFinite, p.y.isFinite else { return false }
        guard abs(p.x - frame.midX) > 2 || abs(p.y - frame.midY) > 2 || ratio > 1.015 || ratio < 0.93 else { return false }
        let desired = max(rect.width / frame.width, rect.height / frame.height)
        let anchor = map.convert(map.centerCoordinate, toPointTo: self)
        let focus = mid + Pin(anchor.x - frame.midX, anchor.y - frame.midY) * desired
        guard MKMapRect.world.contains(focus.map), let camera = map.camera.copy() as? MKMapCamera else { return false }
        camera.centerCoordinate = focus.coordinate
        camera.centerCoordinateDistance *= ratio.clamped(0.25, 5)
        map.setCamera(camera, animated: false)
        return true
    }

    #if DEBUG && targetEnvironment(simulator)
    private func routeFitReport() -> String {
        guard apple != nil, let d = drive, !d.trip.demo else { return "No MapKit view" }
        let area = glass.room
        let vertices = d.trip.line.vertices.map(glass.screen)
        let start = glass.screen(d.trip.start)
        let finish = glass.screen(d.trip.finish)
        let fits = vertices.allSatisfy { area.insetBy(dx: 8, dy: 8).contains($0) }
            && area.insetBy(dx: 17, dy: 17).contains(start) && area.contains(finish.shifted(0, -39))
        return "\(fits) in \(area.integral) start \(start) finish \(finish)"
    }
    #endif

    @objc private func frameTick(_ clock: CADisplayLink) {
        if free || apple != nil || window == nil {
            clock.invalidate()
            link = nil
            return
        }
        var a = glass.lens
        let step = previousFrame.map { clock.timestamp - $0 } ?? (clock.targetTimestamp - clock.timestamp)
        previousFrame = clock.timestamp
        let amount = (1 - exp(-max(0.008, step) * 10.5)).clamped(0.08, 0.86)
        let theta = target.bearing - a.bearing
        let turn = atan2(sin(theta), cos(theta))
        a.bearing += turn * amount
        a.focus = a.focus.interpolate(target.focus, amount)
        a.anchor = a.anchor.interpolate(target.anchor, amount)
        a.scale += (target.scale - a.scale) * amount
        if a.focus.to(target.focus) * a.scale < 0.1 && abs(turn) < 0.001 &&
            abs(target.scale - a.scale) < 0.0001 && a.anchor.to(target.anchor) < 0.1 {
            a = target
            clock.invalidate()
            link = nil
        }
        glass.lens = a
        glass.setNeedsDisplay()
    }

    private func releaseFollow() {
        guard !free else { return }
        settling?.cancel()
        free = true
        drive?.manual = true
        glass.following = false
    }
    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began { releaseFollow() }
        if gesture.state == .changed {
            let delta = gesture.translation(in: self)
            gesture.setTranslation(.zero, in: self)
            var l = glass.lens
            let shift = Pin(delta.x, delta.y).rotated(by: l.bearing) * (1 / max(0.02, l.scale))
            l.focus = l.focus - shift
            l.focus.x = l.focus.x.clamped(-850, 2900)
            l.focus.y = l.focus.y.clamped(-500, 2670)
            glass.lens = l
            glass.setNeedsDisplay()
        }
    }
    private func zoom(at p: CGPoint, by amount: Double) {
        releaseFollow()
        var l = glass.lens
        let fixed = l.world(p)
        l.scale = (l.scale * amount).clamped(0.072, 2.2)
        l.focus = l.focus + (fixed - l.world(p))
        glass.lens = l
        glass.setNeedsDisplay()
    }
    @objc private func zoom(_ gesture: UIPinchGestureRecognizer) {
        if gesture.state == .changed {
            zoom(at: gesture.location(in: self), by: gesture.scale)
            gesture.scale = 1
        }
    }
    @objc private func closer(_ gesture: UITapGestureRecognizer) {
        zoom(at: gesture.location(in: self), by: 1.7)
    }
    @objc private func picked(_ gesture: UITapGestureRecognizer) {
        let p = gesture.location(in: self)
        if let match = glass.hits.last(where: { $0.rect.contains(p) }) {
            if let memory = match.memory { drive?.currentMemory = memory }
            else if let item = match.track { drive?.marker(item, boundary: match.boundary) }
            return
        }
        if glass.page == .streets {
            drive?.currentMemory = glass.closest(p)
        } else if drive?.expanded == true {
            drive?.expanded = false
        }
    }
    func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        for child in mapView.subviews {
            guard let gestures = child.gestureRecognizers else { continue }
            for recognizer in gestures {
                if recognizer.state == .began || recognizer.state == .changed {
                    releaseFollow()
                    return
                }
            }
        }
    }
    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) { glass.setNeedsDisplay() }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
}
