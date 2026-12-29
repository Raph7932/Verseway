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
    private var lastBounds: CGRect = .zero
    private var lastLiveFocus: Pin?
    private var lastRoom: MapRoom?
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
    func detach() { link?.invalidate(); link = nil; apple?.delegate = nil }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { link?.invalidate(); link = nil }
    }

    func configure(_ d: Drive, room: MapRoom, reduced: Bool, dark: Bool) {
        drive = d
        self.room = room
        self.reduced = reduced
        if !d.demo && apple == nil {
            let map = MKMapView(frame: bounds)
            map.isPitchEnabled = false
            map.isRotateEnabled = false
            map.showsCompass = false
            map.showsScale = false
            map.showsUserLocation = false
            let config = MKStandardMapConfiguration(elevationStyle: .flat)
            config.pointOfInterestFilter = .excludingAll
            map.preferredConfiguration = config
            map.delegate = self
            insertSubview(map, at: 0)
            apple = map
            glass.apple = map
            liveKey = ""
        } else if d.demo, let map = apple {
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
            apple.layoutMargins = UIEdgeInsets(top: max(0, room.top - 4), left: max(0, room.leading),
                                                bottom: max(0, room.bottom - 4), right: max(0, room.trailing))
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
            let edge = UIEdgeInsets(top: room.top + 48, left: room.leading + 34, bottom: room.bottom + 33, right: room.trailing + 34)
            apple.setVisibleMapRect(targetRect, edgePadding: edge, animated: old && !reduced)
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
                          scale: max(0.82, frame.width / 490))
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
            let display = CADisplayLink(target: self, selector: #selector(frameTick(_:)))
            display.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 60)
            display.add(to: .main, forMode: .common)
            link = display
        }
    }

    @objc private func frameTick(_ clock: CADisplayLink) {
        if free || apple != nil || window == nil {
            clock.invalidate()
            link = nil
            return
        }
        var a = glass.lens
        let amount = (1 - exp(-max(0.008, clock.targetTimestamp - clock.timestamp) * 10.5)).clamped(0.08, 0.65)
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
