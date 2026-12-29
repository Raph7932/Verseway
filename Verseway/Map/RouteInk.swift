import UIKit
import MapKit

struct Hit {
    let rect: CGRect
    var track: Slice? = nil
    var memory: UUID? = nil
    var boundary = false
}

extension CGPoint {
    func shifted(_ dx: CGFloat = 0, _ dy: CGFloat = 0) -> Self { .init(x: x + dx, y: y + dy) }
    func box(_ size: CGFloat) -> CGRect { CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size) }
}

@MainActor
final class RouteInk: UIView {
    weak var apple: MKMapView?
    weak var drive: Drive?
    var room = CGRect.zero
    var lens = Lens()
    var dark = false
    var page = Page.plan
    var route = London.home
    var time = 0.0
    var segments: [Slice] = []
    var memories: [StreetPlay] = []
    var selectedID: UUID?
    var following = false
    var actual: Pin?
    var outside = false
    var hits: [Hit] = []
    private var car = Assets.image("Car")
    private var blocked: [CGRect] = []
    private var traces: [(UUID, PathLine)] = []

    func screen(_ point: Pin) -> CGPoint {
        if let apple { return apple.convert(point.coordinate, toPointTo: self) }
        return lens.project(point)
    }

    func closest(_ screenPoint: CGPoint) -> UUID? {
        let pin = Pin(screenPoint.x, screenPoint.y)
        var limit = 18.0
        var id: UUID?
        for (key, line) in traces {
            let distance = line.nearest(pin).separation
            if distance <= limit { limit = distance; id = key }
        }
        return id
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0, room.height > 0 else { return }
        hits = []
        blocked = []
        traces = []
        if apple == nil {
            LondonPainter(ctx: context, lens: lens, dark: dark, bounds: bounds).draw()
        }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch page {
        case .streets: paintMemories(context)
        case .places: drawCar(screen(London.origin), angle: (London.bridge - London.origin).heading - lens.bearing, context)
        default: paintRoute(context)
        }
    }

    private func paintRoute(_ ctx: CGContext) {
        let heading = route.line.heading(at: route.fraction(at: time))
        let position = (outside ? actual : nil) ?? route.position(at: time)
        let here = screen(position)
        let goal = screen(route.finish)
        let width: CGFloat = following ? 16 : (room.width > 600 ? 12 : 9.6)
        let arrival = page == .arrived
        let inactive = dark ? UIColor(rgb: 0x8892A2) : UIColor(rgb: 0xABB2BC)
        let angle = heading - (apple == nil ? lens.bearing : 0)
        if !arrival {
            let full = route.line.vertices.map(screen)
            ctx.road(full, UIColor(rgb: 0x233C5A, alpha: 0.48), width + 3)
            ctx.road(full, inactive, width)
            for item in segments {
                let points = route.shape(from: item.from, to: item.to).map(screen)
                ctx.road(points, item.song.paint.scaled(0.71), width + 2.4)
                ctx.road(points, item.song.paint, width)
            }
            var dots: [CGPoint] = []
            for (previous, item) in zip(segments, segments.dropFirst()) {
                let at = screen(route.position(at: item.from))
                if !bounds.contains(at) || dots.contains(where: { hypot(at.x - $0.x, at.y - $0.y) < width * 2.6 }) { continue }
                dots.append(at)
                ctx.disk(at, radius: width * 0.57 + 1, color: item.song.paint.scaled(0.54))
                ctx.disk(at, radius: width * 0.49, color: .white)
                hits.append(Hit(rect: at.box(38), track: previous, boundary: true))
            }
        }
        if !arrival && page == .trip, let next = route.cues.first(where: { $0.time > time }),
           next.move != .finish, following {
            let at = screen(route.position(at: next.time))
            if room.insetBy(dx: 12, dy: 26).contains(at), hypot(at.x - here.x, at.y - here.y) > 64 {
                ctx.disk(at, radius: 10, color: .white)
                ctx.disk(at, radius: 6, color: segments.first?.song.paint.scaled(0.72) ?? .systemBlue)
            }
        }
        let home = route.title == "Home"
        let destinationIcon = home ? "house.fill" : route.title == "Work" ? "briefcase.fill" :
            route.title == "Rose Café" ? "cup.and.saucer.fill" : "mappin"
        let pin = arrival ? goal.shifted(41, -28) : goal.shifted(0, -25)
        if bounds.insetBy(dx: -55, dy: -50).contains(pin) {
            let tint = home ? UIColor(rgb: 0x2FACDF) : UIColor(rgb: 0xF04355)
            shapePin(pin, tint: tint, symbol: destinationIcon, ctx)
            blocked.append(pin.box(51))
        }
        blocked.append(here.box(68))
        if !arrival {
            var placed: [CGPoint] = []
            var lastCover: String?
            let dense = segments.count > 10
            let size: CGFloat = room.width > 600 ? 48 : (dense ? 34 : 41)
            for item in segments {
                // Anchor the pin to the song's stretch of road. At high zoom, use its next boundary.
                let t = following ? item.to : item.middle
                let point = screen(route.position(at: t))
                if following && item.to >= route.duration - 1 { continue }
                if dense {
                    if placed.count >= 12 { break }
                    if lastCover == item.song.id { continue }
                    if placed.contains(where: { hypot(point.x - $0.x, point.y - $0.y) < size * 1.95 }) { continue }
                }
                let f = route.fraction(at: t)
                let theta = route.line.heading(at: f) - (apple == nil ? lens.bearing : 0)
                let before = hits.count
                placeArtwork(item.song, near: point, theta: theta, track: item, size: size, ctx)
                if hits.count > before {
                    lastCover = item.song.id
                    placed.append(point)
                }
            }
        }
        drawCar(here, angle: angle, ctx)
    }

    private func paintMemories(_ ctx: CGContext) {
        for entry in memories.reversed() {
            let points = entry.points.map(screen)
            guard !points.isEmpty else { continue }
            let focused = entry.id == selectedID
            let w: CGFloat = focused ? 10 : 6.5
            let paint = entry.song.paint.withAlphaComponent(selectedID == nil || focused ? 1 : 0.62)
            if focused { ctx.road(points, .white, w + 5.5) }
            ctx.road(points, paint.scaled(0.63), w + 1.8)
            ctx.road(points, paint, w)
            if points.count == 1 {
                ctx.disk(points[0], radius: w, color: paint)
            }
            traces.append((entry.id, PathLine(points.map { Pin($0.x, $0.y) })))
        }
        let list = memories.filter { $0.id == selectedID } + memories.filter { $0.id != selectedID }
        for entry in list.prefix(12) {
            let anchor = entry.path.point(at: 0.48)
            placeArtwork(entry.song, near: screen(anchor), theta: 0, memory: entry.id,
                         size: entry.id == selectedID ? 49 : 36, ctx)
        }
    }

    private func placeArtwork(_ song: Song, near p: CGPoint, theta: Double, track: Slice? = nil,
                              memory: UUID? = nil, size: CGFloat, _ ctx: CGContext) {
        guard room.insetBy(dx: -15, dy: -10).contains(p) else { return }
        let step = size * 0.58 + 5
        let side: CGFloat = p.x > room.midX ? -1 : 1
        let candidates: [CGPoint]
        if memory != nil {
            candidates = [p, p.shifted(0, -step), p.shifted(step, 0)]
        } else if abs(cos(theta)) > 0.7 {
            candidates = [p.shifted(step * side, -8), p.shifted(-step * side, -8), p.shifted(0, -step), p]
        } else {
            candidates = [p.shifted(0, -step), p.shifted(0, step), p]
        }
        guard let chosen = candidates.first(where: { c in
            let r = c.box(size + 5)
            return room.insetBy(dx: 1, dy: 0).contains(r) && !blocked.contains { $0.intersects(r) }
        }) else { return }
        blocked.append(chosen.box(size + 9))
        let r = chosen.box(size)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2.5), blur: 5, color: UIColor.black.withAlphaComponent(0.30).cgColor)
        UIColor.white.setFill()
        let bubble = UIBezierPath(roundedRect: r, cornerRadius: size * 0.235)
        if p != chosen {
            let sign: CGFloat = chosen.y < p.y ? 1 : -1
            let tri = UIBezierPath()
            if abs(p.x - chosen.x) < 5 {
                tri.move(to: chosen.shifted(-8, sign * (size / 2 - 3)))
                tri.addLine(to: p)
                tri.addLine(to: chosen.shifted(8, sign * (size / 2 - 3)))
            } else {
                let signX: CGFloat = chosen.x < p.x ? 1 : -1
                tri.move(to: chosen.shifted(signX * (size / 2 - 2), -4))
                tri.addLine(to: p)
                tri.addLine(to: chosen.shifted(signX * (size / 2 - 2), 10))
            }
            tri.close()
            tri.fill()
        }
        bubble.fill()
        ctx.restoreGState()
        ctx.saveGState()
        let inner = r.insetBy(dx: 2.3, dy: 2.3)
        UIBezierPath(roundedRect: inner, cornerRadius: size * 0.18).addClip()
        song.paint.setFill()
        UIRectFill(inner)
        if let image = Covers.shared.image(song) { image.draw(in: inner) }
        else { symbol("music.note", at: chosen, size: size / 2) }
        ctx.restoreGState()
        hits.append(Hit(rect: r.insetBy(dx: -5, dy: -5), track: track, memory: memory))
    }

    private func shapePin(_ p: CGPoint, tint: UIColor, symbol name: String, _ ctx: CGContext) {
        ctx.saveGState()
        let outer = UIBezierPath()
        outer.move(to: p.shifted(-16, 10))
        outer.addLine(to: p.shifted(0, 26))
        outer.addLine(to: p.shifted(16, 10))
        outer.close()
        UIColor.white.setFill()
        outer.fill()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: UIColor.black.withAlphaComponent(0.20).cgColor)
        ctx.disk(p, radius: 22, color: .white)
        ctx.restoreGState()
        ctx.disk(p, radius: 19.7, color: tint)
        symbol(name, at: p, size: 18)
    }
    private func symbol(_ name: String, at point: CGPoint, size: CGFloat) {
        let conf = UIImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        if let image = UIImage(systemName: name, withConfiguration: conf)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
            image.draw(at: point.shifted(-image.size.width / 2, -image.size.height / 2))
        }
    }
    private func drawCar(_ at: CGPoint, angle: Double, _ ctx: CGContext) {
        let h: CGFloat = following ? 64 : 54
        ctx.saveGState()
        ctx.translateBy(x: at.x, y: at.y)
        ctx.rotate(by: angle)
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: UIColor.black.withAlphaComponent(0.46).cgColor)
        if let car { car.draw(in: CGRect(x: -h / 3, y: -h / 2, width: 2 * h / 3, height: h)) }
        else { ctx.disk(.zero, radius: 11, color: .systemRed) }
        ctx.restoreGState()
    }
}

extension CGContext {
    func disk(_ p: CGPoint, radius: CGFloat, color: UIColor) {
        setFillColor(color.cgColor)
        fillEllipse(in: p.box(radius * 2))
    }
    func road(_ points: [CGPoint], _ color: UIColor, _ width: CGFloat) {
        guard points.count >= 2 else { return }
        beginPath()
        addLines(between: points)
        setStrokeColor(color.cgColor)
        setLineWidth(width)
        strokePath()
    }
    func shape(_ points: [CGPoint], color: UIColor) {
        guard points.count >= 3 else { return }
        beginPath()
        addLines(between: points)
        closePath()
        setFillColor(color.cgColor)
        fillPath()
    }
}
