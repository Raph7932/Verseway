import XCTest
@testable import VersewayCore

final class RouteTests: XCTestCase {
    func testReferenceDurationsAndCovers() {
        let music = Soundtrack()
        let choices = London.favourites.flatMap { $0 }
        XCTAssertEqual(choices.map(\.duration), [780, 900, 660, 480])
        XCTAssertEqual(choices.map { music.mapping(from: 0, until: $0.duration, rate: 10).count }, [4, 5, 4, 3])
        let plan = music.mapping(from: 0, until: 780, rate: 10)
        XCTAssertEqual(plan.slices.map(\.song.hue), [0, 1, 2, 3])
        XCTAssertEqual(plan.slices.last!.secondsLeftAtEnd, 66, accuracy: 0.01)
        XCTAssertEqual(Measures.imperial.distance(London.home.metres), "1.9 mi")
        XCTAssertEqual(Measures.metric.distance(London.home.metres), "3.1 km")
    }

    func testDetourDoesNotTeleport() {
        let a = London.home, b = London.long
        XCTAssertEqual(b.duration - a.duration, 120)
        XCTAssertEqual(a.start, b.start)
        XCTAssertEqual(a.finish, b.finish)
        for i in stride(from: 0.0, through: a.splitTime!, by: 0.5) {
            XCTAssertLessThan(a.position(at: i).to(b.position(at: i)), 0.00001)
        }
        XCTAssertGreaterThan(a.position(at: 500).to(b.position(at: 500)), 200)
    }

    func testAllRoutesAreContinuousAndInvertible() {
        for trip in London.favourites.flatMap({ $0 }) {
            XCTAssertGreaterThan(trip.line.length, 0)
            XCTAssertEqual(trip.fraction(at: -1), 0)
            XCTAssertEqual(trip.fraction(at: trip.duration + 1), 1)
            var f = 0.0
            for t in stride(from: 0.0, through: trip.duration, by: 1.5) {
                let next = trip.fraction(at: t)
                XCTAssertGreaterThanOrEqual(next, f)
                XCTAssertEqual(trip.time(at: next), t, accuracy: 0.001)
                XCTAssertLessThan(trip.line.nearest(trip.position(at: t)).separation, 0.001)
                f = next
            }
        }
    }

    func testPolylineAvoidsCornerCutting() {
        let l = PathLine([.zero, .zero, Pin(100, 0), Pin(100, 100)])
        XCTAssertEqual(l.cut(0.25, 0.75), [Pin(50, 0), Pin(100, 0), Pin(100, 50)])
        XCTAssertEqual(l.nearest(Pin(102, 40)).fraction, 0.7, accuracy: 0.00001)
        XCTAssertEqual(PathLine([]).point(at: 0.4), .zero)
        XCTAssertEqual(PathLine([.zero, .zero]).nearest(Pin(1, 1)).fraction, 0)
        XCTAssertEqual(l.nearest(Pin(-2, 90)).point, .zero)
    }

    func testRefrainOnlyWhenSynchronized() {
        var q = Soundtrack()
        XCTAssertTrue(q.refrainMatches(after: London.home.cues[0].time, rate: 10))
        XCTAssertEqual(London.home.cues[0].time / 10, q.current.refrain)
        q.offset = 9.4
        XCTAssertTrue(q.refrainMatches(after: 5, rate: 10))
        XCTAssertFalse(q.refrainMatches(after: 14, rate: 10))
        q.skip(1)
        XCTAssertFalse(q.refrainMatches(after: 5, rate: 10))
    }

    func testSongCountIsHalfOpen() {
        let q = Soundtrack()
        XCTAssertEqual(q.mapping(from: 0, until: 216, rate: 10).count, 1)
        XCTAssertEqual(q.mapping(from: 0, until: 216.1, rate: 10).count, 2)
        XCTAssertEqual(q.mapping(from: 420, until: 420, rate: 1).count, 0)
        XCTAssertEqual(q.mapping(from: 0, until: 780, rate: 10).slices.map(\.from), [0, 216, 420, 612])
    }

    func testSkipOnlyRedrawsTheRemainingRoad() {
        var q = Soundtrack()
        q.offset = 14
        let a = q.mapping(from: 140, until: 780, rate: 10)
        XCTAssertEqual(a.slices.first!.to, 216, accuracy: 0.001)
        q.skip(2)
        let b = q.mapping(from: 140, until: 780, rate: 10)
        XCTAssertEqual(b.slices.first!.from, 140)
        XCTAssertEqual(b.slices.first!.to, 332, accuracy: 0.001)
        XCTAssertEqual(b.slices.first!.song.id, "blue")
        XCTAssertEqual(b.slices.last?.to, 780)
        q.skip(-3)
        XCTAssertEqual(q.index, 4)
    }

    func testShuffleRepeatAndInvalidMedia() {
        var q = Soundtrack()
        q.select(3)
        q.offset = 8
        let remember = q.current
        q.shuffle()
        XCTAssertEqual(remember, q.current)
        XCTAssertEqual(q.offset, 8)
        XCTAssertEqual(Set(q.songs), Set(Song.drive))
        q.shuffle()
        XCTAssertEqual(q.index, 3)
        q.repeatOne = true
        q.skip(1, automatic: true)
        XCTAssertEqual(q.index, 3)
        XCTAssertEqual(q.offset, 0)
        XCTAssertTrue(q.mapping(from: 0, until: 780, rate: 10).slices.allSatisfy { $0.song == remember })
        q.load([Song(id: "a", title: "Invalid", artist: "", duration: .nan, hue: 0)])
        XCTAssertEqual(q.current, remember)
    }

    func testBoundedLongTrip() {
        var q = Soundtrack()
        q.load([Song(id: "test", title: "Short", artist: "", duration: 2, hue: 0)])
        let plan = q.mapping(from: 0, until: 10001, rate: 1)
        XCTAssertEqual(plan.count, 5001)
        XCTAssertEqual(plan.slices.count, 256)
    }

    func testHistorySeparatesListeningAndMotion() throws {
        var b = StreetBook()
        let song = Song.drive[0]
        let turn = London.home.cues[0].time
        b.recordDemo(London.home, song: song, from: 0, to: turn - 1)
        XCTAssertEqual(b.plays.map(\.street), ["Chelsea Bridge"])
        // A single update can span both sides of the musical turn.
        b.recordDemo(London.home, song: song, from: turn - 1, to: turn + 1)
        XCTAssertEqual(b.plays.count, 2)
        XCTAssertEqual(b.plays[0].street, "Chelsea Embankment")
        XCTAssertEqual(b.plays[1].count, 1)
        XCTAssertEqual(b.plays[1].points.last, b.plays[0].points.first)
        b.recordDemo(London.home, song: song, from: turn + 1, to: turn + 20)
        XCTAssertEqual(b.plays[0].count, 1)
        b.markSongChange()
        b.recordDemo(London.home, song: song, from: turn + 20, to: turn + 40)
        XCTAssertEqual(b.plays[0].count, 2)
        b.record(street: "Chelsea Embankment", song: song, demo: false, points: [.zero])
        XCTAssertEqual(b.plays.count, 3)
        let encoded = try JSONEncoder().encode(b.plays)
        XCTAssertEqual(try JSONDecoder().decode([StreetPlay].self, from: encoded), b.plays)
        b.erase(demo: false)
        XCTAssertEqual(b.plays.count, 2)
        b.forget(b.plays[0].id)
        XCTAssertEqual(b.plays.count, 1)
    }

    func testLocationQualityAndArrival() {
        var tracker = TraceTracker()
        let t = London.home
        XCTAssertEqual(tracker.accept(t.start, accuracy: 120, age: 1, on: t), .unreliable)
        XCTAssertEqual(tracker.accept(t.start, accuracy: 10, age: 120, on: t), .unreliable)
        XCTAssertEqual(tracker.accept(t.start, accuracy: 10, age: 1, on: t), .progress(0))
        XCTAssertEqual(tracker.accept(.zero, accuracy: 10, age: 1, on: t), .unreliable)
        XCTAssertEqual(tracker.accept(.zero, accuracy: 10, age: 1, on: t), .outside)
        XCTAssertNotEqual(tracker.accept(t.finish, accuracy: 10, age: 1, on: t), .arrived)
        XCTAssertEqual(tracker.accept(t.finish, accuracy: 10, age: 1, on: t), .arrived)
    }
}
