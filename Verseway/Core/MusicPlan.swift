import Foundation

struct Song: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let artist: String
    /// Measured media duration, never inflated for display during regular playback.
    let duration: Double
    let hue: Int
    var asset: String? = nil
    var file: String? = nil
    var persistentID: UInt64? = nil
    var refrain: Double? = nil
    var valid: Bool { duration.isFinite && duration >= 1 && duration <= 86400 }

    static let drive: [Song] = [
        Song(id: "rose", title: "Left on Rose", artist: "Mila North", duration: 21.6, hue: 0, asset: "Rose", refrain: 9.9),
        Song(id: "traffic", title: "Slow Traffic", artist: "The Signals", duration: 20.4, hue: 1, asset: "Traffic"),
        Song(id: "blue", title: "Blue Umbrella", artist: "June & Co", duration: 19.2, hue: 2, asset: "Umbrella"),
        Song(id: "train", title: "Last Train", artist: "Night Bus Choir", duration: 23.4, hue: 3, asset: "Train"),
        Song(id: "lights", title: "River Lights", artist: "Halden", duration: 21.6, hue: 4, asset: "River")
    ]
    static let afterDark = [drive[2], drive[3], drive[4], drive[0], drive[1]]
}

struct Slice: Identifiable, Equatable {
    let id: Int
    let index: Int
    let song: Song
    let from: Double
    let to: Double
    var middle: Double { (from + to) / 2 }
    let secondsLeftAtEnd: Double

    func endpoint(on trip: Journey, units: Measures) -> String {
        if to >= trip.duration - 0.001 {
            if secondsLeftAtEnd < 0.1 { return "Ends at \(trip.title)" }
            return Copy.remaining(secondsLeftAtEnd) + " at \(trip.title)"
        }
        if trip.demo {
            return "Ends on \(trip.cue(at: max(0, to - 0.01)).street)"
        }
        let distance = units.distance(trip.metres * trip.fraction(at: to))
        return "Ends about \(distance) into your trip"
    }
}

struct SongMap {
    let count: Int
    /// The first 256 segments are sufficient for map pins even on exceptionally long trips.
    let slices: [Slice]

    static func make(queue: [Song], index: Int, position: Double, start: Double, end: Double,
                     rate: Double, repeatOne: Bool = false) -> Self {
        guard !queue.isEmpty, queue.indices.contains(index), rate > 0, rate.isFinite,
              end.isFinite, start.isFinite, end > start, position.isFinite else { return .init(count: 0, slices: []) }
        let initial = queue[index]
        guard initial.valid else { return .init(count: 0, slices: []) }
        var pieces: [Slice] = []
        var time = start, offset = position.clamped(0, initial.duration), cursor = index
        let epsilon = 0.00001
        var count = 0
        while end - time > epsilon, count < 256 {
            let song = queue[cursor]
            guard song.valid else { return .init(count: count, slices: pieces) }
            let next = time + (song.duration - offset) * rate
            if next - time > epsilon {
                pieces.append(Slice(id: count, index: cursor, song: song, from: time, to: min(end, next),
                                    secondsLeftAtEnd: max(0, next - end)))
                count += 1
            }
            if !repeatOne { cursor = (cursor + 1) % queue.count }
            time = next
            offset = 0
        }

        if end - time > epsilon {
            let cycle = (repeatOne ? initial.duration : queue.reduce(0) { $0 + $1.duration }) * rate
            guard cycle > 0, cycle.isFinite, queue.allSatisfy(\.valid) else { return .init(count: count, slices: pieces) }
            let cycles = floor((end - time) / cycle).clamped(0, 1_000_000)
            count += Int(cycles) * (repeatOne ? 1 : queue.count)
            time += cycles * cycle
            for _ in queue.indices where end - time > epsilon {
                count += 1
                time += queue[cursor].duration * rate
                if !repeatOne { cursor = (cursor + 1) % queue.count }
            }
        }
        return .init(count: count, slices: pieces)
    }
}

struct Soundtrack {
    private(set) var songs = Song.drive
    private(set) var index = 0
    var offset = 0.0
    var repeatOne = false
    var shuffled = false
    private var original = Song.drive
    var current: Song { songs[index] }
    /// Mixed favourites must never accelerate a personal recording or change speed mid-trip.
    private(set) var isSample = true

    mutating func load(_ items: [Song], startingAt index: Int = 0) {
        let valid = items.filter(\.valid)
        guard !valid.isEmpty else { return }
        isSample = valid.allSatisfy { $0.asset != nil }
        songs = valid
        original = valid
        shuffled = false
        repeatOne = false
        select(index)
    }

    mutating func select(_ newIndex: Int) {
        index = (newIndex % songs.count + songs.count) % songs.count
        offset = 0
    }

    mutating func skip(_ amount: Int, automatic: Bool = false) {
        if automatic && repeatOne { offset = 0; return }
        select(index + amount)
    }

    mutating func shuffle() {
        guard songs.count > 1 else { return }
        let now = current, oldOffset = offset
        if shuffled {
            songs = original
            index = songs.firstIndex(of: now) ?? 0
        } else {
            var rest = songs
            rest.remove(at: index)
            rest.shuffle()
            if rest.count > 1 && rest == Array(songs.dropFirst()) { rest.swapAt(0, 1) }
            songs = [now] + rest
            index = 0
        }
        offset = oldOffset
        shuffled.toggle()
    }

    func mapping(from: Double, until: Double, rate: Double) -> SongMap {
        SongMap.make(queue: songs, index: index, position: offset, start: from, end: until,
                     rate: rate, repeatOne: repeatOne)
    }

    /// Only explicitly tagged media can earn a musical cue. Route timing is never changed.
    func refrainMatches(after interval: Double, rate: Double, overriding marker: Double? = nil) -> Bool {
        guard let marker = marker ?? current.refrain, marker >= 0, marker < current.duration, interval >= 0 else { return false }
        return abs((marker - offset) * rate - interval) < max(1.5, rate * 0.6)
    }
}

enum Measures: String, CaseIterable, Identifiable, Codable {
    case metric, imperial
    var id: String { rawValue }
    var speedUnit: String { self == .metric ? "km/h" : "mph" }
    func speed(_ mps: Double) -> String {
        let amount = (max(0, mps) * (self == .metric ? 3.6 : 2.236936)).rounded()
        return "\(Int(amount.clamped(0, 999)))"
    }
    func distance(_ metres: Double) -> String {
        if self == .metric, metres < 950 { return "\(max(0, Int((metres / 10).rounded()) * 10)) m" }
        if self == .imperial, metres < 145 { return "\(max(0, Int((metres * 3.28084 / 10).rounded()) * 10)) ft" }
        let value = metres / (self == .imperial ? 1609.344 : 1000)
        return String(format: "%.1f", value) + (self == .imperial ? " mi" : " km")
    }
}

enum Copy {
    static func minutes(_ seconds: Double) -> Int { max(0, Int(ceil(seconds / 60 - 0.000001))) }
    static func songs(_ n: Int) -> String { n == 1 ? "1 song" : "\(n) songs" }
    static func clock(_ seconds: Double) -> String {
        let n = Int(max(0, seconds))
        return String(format: "%d:%02d", n / 60, n % 60)
    }
    static func remaining(_ seconds: Double) -> String {
        let n = Int(ceil(max(0, seconds)))
        return n < 60 ? "\(n) sec left" : "\(n / 60) min \(n % 60) sec left"
    }
}
