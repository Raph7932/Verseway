import Foundation

struct StreetPlay: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let street: String
    let song: Song
    let demo: Bool
    var count: Int
    var last: Date
    var points: [Pin]
    var path: PathLine { PathLine(points) }

    init(street: String, song: Song, demo: Bool, count: Int = 1, last: Date = Date(), points: [Pin]) {
        self.id = UUID()
        self.street = street
        self.song = song
        self.demo = demo
        self.count = count
        self.last = last
        self.points = points
    }
}

/// Keep at most one recent trace for each street–song pair. A pause starts no new play.
struct StreetBook {
    private(set) var plays: [StreetPlay]
    private var active: UUID?
    private var heard: Set<UUID> = []
    static let maxEntries = 300

    init(plays: [StreetPlay] = []) {
        self.plays = Array(plays.filter {
            !$0.points.isEmpty && $0.points.allSatisfy { $0.x.isFinite && $0.y.isFinite } && $0.song.valid
        }.prefix(Self.maxEntries))
    }

    mutating func markSongChange() { active = nil; heard.removeAll() }
    mutating func gap() { active = nil }

    mutating func record(street: String, song: Song, demo: Bool, points: [Pin], now: Date = Date()) {
        guard !street.isEmpty, !points.isEmpty, song.valid else { return }
        if let i = plays.firstIndex(where: { $0.street == street && $0.song.id == song.id && $0.demo == demo }) {
            var item = plays.remove(at: i)
            if item.id != active {
                if !heard.contains(item.id) { item.count += 1 }
                item.points = []
            }
            for p in points where p != item.points.last { item.points.append(p) }
            if item.points.count > 256 {
                let last = item.points.last
                item.points = item.points.enumerated().compactMap { $0.offset.isMultiple(of: 2) ? $0.element : nil }
                if let last, item.points.last != last { item.points.append(last) }
            }
            item.last = now
            plays.insert(item, at: 0)
            active = item.id
        } else {
            let item = StreetPlay(street: street, song: song, demo: demo, last: now,
                                  points: Array(points.suffix(256)))
            plays.insert(item, at: 0)
            active = item.id
            if plays.count > Self.maxEntries { plays.removeLast() }
        }
        if let active { heard.insert(active) }
    }

    mutating func recordDemo(_ trip: Journey, song: Song, from a: Double, to b: Double) {
        guard trip.demo, b > a else { return }
        var start = 0.0
        for cue in trip.cues {
            let lo = max(start, a), hi = min(cue.time, b)
            if hi > lo {
                record(street: cue.street, song: song, demo: true, points: trip.shape(from: lo, to: hi))
            }
            start = cue.time
        }
    }

    mutating func forget(_ id: UUID) {
        plays.removeAll { $0.id == id }
        heard.remove(id)
        if active == id { gap() }
    }

    mutating func erase(demo: Bool) {
        plays.removeAll { $0.demo == demo }
        markSongChange()
    }

    static func samples(now: Date = Date()) -> [StreetPlay] {
        let grid = London.grid
        var result: [StreetPlay] = []
        for (i, road) in grid.enumerated() {
            let song = Song.drive[(i * 3 + 1) % 5]
            let route = PathLine(road.points)
            let t = Double((i * 17) % 57) / 100
            let slice = route.cut(t, min(1, t + Double(18 + (i * 7) % 38) / 100))
            result.append(StreetPlay(street: road.name, song: song, demo: true, count: 1 + i % 7,
                                     last: now.addingTimeInterval(-86400 * Double(i + 4)), points: slice))
        }
        let named: [(String, Int, Int, [Pin])] = [
            ("King’s Road", 0, 14, London.office),
            ("Fulham Road", 2, 6, [Pin(-300, 1260), Pin(429, 930), Pin(1035, 632)]),
            ("Chelsea Embankment", 4, 9, London.bank),
            ("Sydney Street", 3, 4, London.garden),
            ("Beaufort Street", 1, 3, Array(London.beaufort[1...3]))
        ]
        return named.enumerated().map { (i, a) in
            StreetPlay(street: a.0, song: Song.drive[a.1], demo: true, count: a.2,
                       last: now.addingTimeInterval(-86400 * Double(i + 1)), points: a.3)
        } + result
    }
}

struct Avenue: Sendable {
    let name: String
    let points: [Pin]
    init(_ name: String, _ points: [Pin]) { self.name = name; self.points = points }
}

extension London {
    /// Secondary streets in the hand-drawn Chelsea example, also used by the history view.
    static let grid: [Avenue] = {
        let cross = ["Harcourt Terrace", "Redcliffe Place", "Cranley Gardens", "Evelyn Gardens",
                     "Drayton Gardens", "Bury Walk", "Old Church Street", "Dovehouse Street",
                     "Dudmaston Lane", "Charles Street", "Radnor Walk", "Smith Street", "Flood Street",
                     "Swan Walk", "Tite Street", "Franklin’s Row", "Royal Avenue", "Tedworth Square",
                     "Walpole Street", "Sloane Gardens", "Lower Sloane Street", "Ebury Road"]
        let along = ["Walton Street", "Milner Street", "Brompton Avenue", "Lennox Gardens", "Mossop Street",
                     "Cale Street", "Ixworth Place", "Brittens Street", "St Luke’s Street", "Arthur Street",
                     "Burnsall Street", "Jubilee Place", "Oakley Gardens", "Paradise Walk"]
        var roads: [Avenue] = []
        for (i, name) in cross.enumerated() {
            let x = Double(i) * 124 - 370
            let bottom = 1500 - x * 0.155
            let shift = Double(i % 4) * 18
            roads.append(Avenue(name, [Pin(x - 460, 160 + shift), Pin(x - 285, 555 + shift),
                                       Pin(x - 115, bottom - 225), Pin(x, bottom)]))
        }
        for (i, name) in along.enumerated() {
            let y = Double(i) * 107 + 230
            let x = Double(10 + i % 3 * 136)
            roads.append(Avenue(name, [Pin(x - 420, y + 135), Pin(x + 390, y - 202), Pin(x + 770, y - 360),
                                       Pin(x + 1460, y - 628), Pin(x + 2270, y - 930)]))
        }
        return roads
    }()
}

struct TraceTracker {
    enum State: Equatable { case unreliable, outside, progress(Double), arrived }
    var lastTime = 0.0
    var outsideHits = 0
    var endHits = 0
    mutating func accept(_ point: Pin, accuracy: Double, age: Double, on trip: Journey) -> State {
        guard (0...65).contains(accuracy), (-3...15).contains(age), trip.line.length > 0 else {
            endHits = 0
            outsideHits = 0
            return .unreliable
        }
        let scale = trip.line.length / trip.metres
        let near = trip.line.nearest(point, hint: trip.fraction(at: lastTime), tolerance: 12 * scale)
        guard near.separation / scale < max(48, accuracy * 1.5) else {
            outsideHits += 1
            endHits = 0
            return outsideHits >= 2 ? .outside : .unreliable
        }
        outsideHits = 0
        let t = trip.time(at: near.fraction)
        if point.to(trip.finish) / scale < 30 && near.fraction > 0.94 && accuracy < 35 {
            endHits += 1
            if endHits >= 2 { return .arrived }
        } else {
            endHits = 0
        }
        if t < lastTime && (trip.fraction(at: lastTime) - near.fraction) * trip.metres < 18 {
            return .progress(lastTime)
        }
        lastTime = min(t, max(0, trip.duration - 0.1))
        return .progress(lastTime)
    }
}
