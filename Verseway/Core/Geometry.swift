import Foundation

extension Comparable {
    func clamped(_ lo: Self, _ hi: Self) -> Self { Swift.min(hi, Swift.max(self, lo)) }
}

/// East is positive x, south is positive y. Demo uses local metres and live trips use MKMapPoints.
struct Pin: Codable, Equatable, Hashable, Sendable {
    var x: Double
    var y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    static let zero = Pin(0, 0)
    static func - (lhs: Self, rhs: Self) -> Self { Pin(lhs.x - rhs.x, lhs.y - rhs.y) }
    static func + (lhs: Self, rhs: Self) -> Self { Pin(lhs.x + rhs.x, lhs.y + rhs.y) }
    static func * (lhs: Self, k: Double) -> Self { Pin(lhs.x * k, lhs.y * k) }
    var magnitude: Double { hypot(x, y) }
    func to(_ target: Self) -> Double { (target - self).magnitude }
    func interpolate(_ target: Self, _ f: Double) -> Self { self + (target - self) * f }
    var heading: Double { atan2(x, -y) }
    func rotated(by radians: Double) -> Self {
        Pin(x * cos(radians) - y * sin(radians), x * sin(radians) + y * cos(radians))
    }
}

struct Foot: Equatable, Sendable {
    var fraction: Double
    var separation: Double
    var point: Pin
}

/// All distances use the same cumulative length table. A bend never cuts across a block.
struct PathLine: Equatable, Sendable {
    let vertices: [Pin]
    let cumulative: [Double]
    var length: Double { cumulative.last ?? 0 }

    init(_ points: [Pin]) {
        var v: [Pin] = []
        var lengths: [Double] = []
        for point in points where point.x.isFinite && point.y.isFinite {
            let delta = v.last?.to(point) ?? 0
            if !v.isEmpty && delta < 0.00001 { continue }
            lengths.append((lengths.last ?? 0) + delta)
            v.append(point)
        }
        vertices = v.isEmpty ? [.zero] : v
        cumulative = lengths.isEmpty ? [0] : lengths
    }

    private func rightIndex(at distance: Double) -> Int {
        var lo = 0, hi = cumulative.count - 1
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if cumulative[mid] < distance { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    func point(at fraction: Double) -> Pin {
        let s = fraction.clamped(0, 1) * length
        let j = rightIndex(at: s)
        guard j > 0 else { return vertices[0] }
        let t = (s - cumulative[j - 1]) / (cumulative[j] - cumulative[j - 1])
        return vertices[j - 1].interpolate(vertices[j], t)
    }

    func heading(at fraction: Double, window: Double = 0.005) -> Double {
        (point(at: fraction + window) - point(at: fraction - window)).heading
    }

    func cut(_ lower: Double, _ upper: Double) -> [Pin] {
        let a = lower.clamped(0, 1), b = upper.clamped(0, 1)
        guard b > a, length > 0 else { return [point(at: a)] }
        var result = [point(at: a)]
        var i = rightIndex(at: a * length)
        while i < vertices.count, cumulative[i] < b * length {
            if cumulative[i] > a * length { result.append(vertices[i]) }
            i += 1
        }
        result.append(point(at: b))
        return result
    }

    /// The optional hint disambiguates crossings without preventing legitimate shortcuts.
    func nearest(_ test: Pin, hint: Double? = nil, tolerance: Double = 0) -> Foot {
        var best = Foot(fraction: 0, separation: test.to(vertices[0]), point: vertices[0])
        guard length > 0 else { return best }
        var score = Double.infinity
        for i in 1..<vertices.count {
            let origin = vertices[i - 1], v = vertices[i] - origin, w = test - origin
            let t = ((w.x * v.x + w.y * v.y) / (v.x * v.x + v.y * v.y)).clamped(0, 1)
            let p = origin + v * t, d = p.to(test)
            let f = (cumulative[i - 1] + t * (cumulative[i] - cumulative[i - 1])) / length
            let penalty = hint.map { min(1, abs(f - $0) * 12) * tolerance } ?? 0
            if d + penalty < score {
                best = Foot(fraction: f, separation: d, point: p)
                score = d + penalty
            }
        }
        return best
    }
}

enum Maneuver: String, Codable, Sendable {
    case left, right, straight, finish, uTurn, slightLeft, slightRight, roundabout
    var symbol: String {
        switch self {
        case .left: return "arrow.turn.up.left"
        case .right: return "arrow.turn.up.right"
        case .slightLeft: return "arrow.up.left"
        case .slightRight: return "arrow.up.right"
        case .uTurn: return "arrow.uturn.down"
        case .straight: return "arrow.up"
        case .roundabout: return "arrow.triangle.2.circlepath"
        case .finish: return "flag.checkered"
        }
    }
    var phrase: String {
        switch self {
        case .left: return "Turn left"
        case .right: return "Turn right"
        case .slightLeft: return "Bear left"
        case .slightRight: return "Bear right"
        case .uTurn: return "Make a U-turn"
        case .straight: return "Continue"
        case .roundabout: return "At the roundabout"
        case .finish: return "Arrive"
        }
    }
    static func from(instruction: String) -> Self {
        let s = instruction.lowercased()
        if s.contains("roundabout") { return .roundabout }
        if s.contains("u-turn") || s.contains("u turn") { return .uTurn }
        if s.contains("arrive") || s.contains("destination") { return .finish }
        if s.contains("left") { return s.contains("slight") || s.contains("bear") ? .slightLeft : .left }
        if s.contains("right") { return s.contains("slight") || s.contains("bear") ? .slightRight : .right }
        return .straight
    }
}

/// A leg's instruction is given at its END. Live legs retain Apple's entire instruction.
struct Leg: Equatable, Sendable {
    var street: String
    var points: [Pin]
    var seconds: Double
    var move: Maneuver
    var next: String
    var instruction: String? = nil
}

struct Cue: Equatable, Sendable {
    var fraction: Double
    var time: Double
    var street: String
    var move: Maneuver
    var next: String
    var instruction: String?
}

struct Journey: Identifiable, Sendable {
    let id: String
    let title: String
    let address: String
    let label: String
    let line: PathLine
    let metres: Double
    let duration: Double
    let cues: [Cue]
    let demo: Bool
    /// Only an explicit starting place enables rehearsal on a MapKit route.
    let previewOrigin: String?
    var simulated: Bool { demo || previewOrigin != nil }
    func clockRate(usingClips: Bool) -> Double { simulated && usingClips ? 10 : 1 }
    let splitTime: Double?
    var start: Pin { line.vertices[0] }
    var finish: Pin { line.vertices.last ?? start }

    init(id: String, title: String, address: String, label: String, metres: Double,
         legs: [Leg], demo: Bool = false, splitTime: Double? = nil, previewOrigin: String? = nil) {
        self.id = id
        self.title = title
        self.address = address
        self.label = label
        self.demo = demo
        self.previewOrigin = previewOrigin
        self.splitTime = splitTime
        var pts: [Pin] = []
        var distance = 0.0, seconds = 0.0
        var list: [Cue] = []
        for leg in legs where !leg.points.isEmpty && leg.seconds.isFinite && leg.seconds > 0 {
            for p in leg.points where p.x.isFinite && p.y.isFinite {
                let d = pts.last?.to(p) ?? 0
                if !pts.isEmpty && d < 0.00001 { continue }
                distance += d
                pts.append(p)
            }
            seconds += leg.seconds
            list.append(Cue(fraction: distance, time: seconds, street: leg.street,
                            move: leg.move, next: leg.next, instruction: leg.instruction))
        }
        self.line = PathLine(pts)
        self.duration = max(1, seconds)
        self.metres = metres > 0 ? metres : max(1, distance)
        if list.isEmpty {
            list = [Cue(fraction: 1, time: 1, street: address, move: .finish, next: title)]
        } else if distance > 0 {
            for i in list.indices { list[i].fraction /= distance }
        }
        list[list.count - 1].fraction = 1
        self.cues = list
    }

    func cueIndex(at time: Double) -> Int {
        cues.firstIndex { $0.time > time + 0.001 } ?? (cues.count - 1)
    }
    func cue(at time: Double) -> Cue { cues[cueIndex(at: time)] }

    func fraction(at time: Double) -> Double {
        let i = cueIndex(at: time)
        let a = i == 0 ? 0 : cues[i - 1].time, b = i == 0 ? 0 : cues[i - 1].fraction
        let t = ((time - a) / max(0.001, cues[i].time - a)).clamped(0, 1)
        return b + (cues[i].fraction - b) * t
    }

    func time(at fraction: Double) -> Double {
        let f = fraction.clamped(0, 1)
        let i = cues.firstIndex { $0.fraction >= f } ?? (cues.count - 1)
        let a = i == 0 ? 0 : cues[i - 1].fraction, b = i == 0 ? 0 : cues[i - 1].time
        let t = ((f - a) / max(0.00000001, cues[i].fraction - a)).clamped(0, 1)
        return b + (cues[i].time - b) * t
    }

    func position(at time: Double) -> Pin { line.point(at: fraction(at: time)) }
    func shape(from a: Double, to b: Double) -> [Pin] { line.cut(fraction(at: a), fraction(at: b)) }
    func metresToTurn(at time: Double) -> Double { max(0, (cue(at: time).fraction - fraction(at: time)) * metres) }
}
