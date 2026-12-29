import XCTest
@testable import VersewayCore

final class RobustnessTests: XCTestCase {
    func testLiveRouteAndChosenStartUseDifferentClocks() {
        let legs = [Leg(street: "Market Street", points: [.zero, Pin(1150, 0)], seconds: 360, move: .finish, next: "Museum")]
        let live = Journey(id: "direct", title: "Museum", address: "", label: "", metres: 1150, legs: legs)
        let rehearsal = Journey(id: "chosen", title: "Museum", address: "", label: "", metres: 1150,
                                 legs: legs, previewOrigin: "Central Station")
        XCTAssertFalse(live.simulated)
        XCTAssertFalse(rehearsal.demo)
        XCTAssertTrue(rehearsal.simulated)
        XCTAssertEqual(rehearsal.clockRate(usingClips: true), 10)
        XCTAssertEqual(rehearsal.clockRate(usingClips: false), 1)
        XCTAssertEqual(live.clockRate(usingClips: true), 1)
        XCTAssertEqual(live.clockRate(usingClips: false), 1)
        let first = Soundtrack().mapping(from: 0, until: 360, rate: 10).slices[0]
        XCTAssertEqual(first.endpoint(on: rehearsal, units: .metric), "Ends about 690 m into your trip")
        var log = StreetBook(plays: [])
        log.recordDemo(rehearsal, song: Song.drive[0], from: 0, to: 73)
        XCTAssertTrue(log.plays.isEmpty)
    }

    func testRouteDotsDescribeSongEndOrArrival() {
        let home = London.home
        let map = Soundtrack().mapping(from: 0, until: home.duration, rate: 10)
        let notes = map.slices.map { $0.endpoint(on: home, units: .imperial) }
        XCTAssertEqual(notes, ["Ends on Chelsea Embankment", "Ends on Oakley Street",
                               "Ends on Sydney Street", "1 min 6 sec left at Home"])
    }

    func testMixedFavouritesKeepOneRealTimeClock() {
        var q = Soundtrack()
        let personal = Song(id: "private", title: "Recording", artist: "", duration: 257, hue: 2, file: "example.m4a")
        q.load([Song.drive[1], personal])
        XCTAssertFalse(q.isSample)
        q.skip(1)
        XCTAssertFalse(q.isSample)
        q.shuffle()
        XCTAssertFalse(q.isSample)
        q.load(Song.afterDark)
        XCTAssertTrue(q.isSample)
    }

    func testStaleFixInterruptsArrivalConfirmation() {
        var tracker = TraceTracker()
        let route = London.home
        XCTAssertNotEqual(tracker.accept(route.finish, accuracy: 8, age: 1, on: route), .arrived)
        XCTAssertEqual(tracker.accept(route.finish, accuracy: 8, age: 45, on: route), .unreliable)
        XCTAssertNotEqual(tracker.accept(route.finish, accuracy: 8, age: 1, on: route), .arrived)
        XCTAssertEqual(tracker.accept(route.finish, accuracy: 8, age: 2, on: route), .arrived)
    }
    func testCoverColourFollowsSaturatedRegionAndIgnoresNeutralPixels() {
        let colour: [UInt8] = [25, 68, 219, 255]
        let neutral: [UInt8] = [230, 232, 230, 255]
        let bytes = Array(repeating: neutral, count: 48) + Array(repeating: colour, count: 16)
        let rgb = AlbumColour.rgb(bytes.flatMap { $0 })!
        XCTAssertGreaterThan(rgb & 255, 200)
        XCTAssertLessThan((rgb >> 16) & 255, 60)
        XCTAssertNil(AlbumColour.rgb(neutral))
        XCTAssertNil(AlbumColour.rgb([]))
        XCTAssertNil(AlbumColour.rgb([200, 20, 99, 0]))
    }
    func testPersonalChorusNeverMovesAnInstruction() {
        var q = Soundtrack()
        q.load([Song(id: "mine", title: "Local", artist: "", duration: 181, hue: 0)])
        q.offset = 70
        XCTAssertFalse(q.refrainMatches(after: 22, rate: 1))
        XCTAssertTrue(q.refrainMatches(after: 22, rate: 1, overriding: 92))
        XCTAssertFalse(q.refrainMatches(after: 20, rate: 1, overriding: 92))
        XCTAssertFalse(q.refrainMatches(after: 112, rate: 1, overriding: 182))
        XCTAssertFalse(q.refrainMatches(after: -1, rate: 1, overriding: 69))
        XCTAssertEqual(q.offset, 70)
    }
    // An independently constructed music clock exercises tracks, skipped starts and partial endings.
    func testProjectionAgainstAbsoluteClock() {
        var rng: UInt64 = 913
        func random(_ cap: Int) -> Int {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return Int((rng >> 32) % UInt64(cap))
        }
        for _ in 0..<320 {
            let lengths = (0...random(11)).map { _ in 1 + random(175) }
            let queue = lengths.enumerated().map { i, value in
                Song(id: "Song \(i)", title: "Title", artist: "Artist", duration: Double(value), hue: i % 5)
            }
            let start = random(lengths.count)
            let offset = random(lengths[start])
            let rate = 1 + random(10)
            let travel = 1 + random(6700)
            let loop = random(5) == 1
            let projection = SongMap.make(queue: queue, index: start, position: Double(offset),
                start: 13, end: Double(travel + 13), rate: Double(rate), repeatOne: loop)
            var clock = -offset * rate
            var cursor = start
            var expectedCount = 0
            while clock < travel {
                let last = clock
                clock += lengths[cursor] * rate
                if expectedCount < 256 {
                    let actual = projection.slices[expectedCount]
                    XCTAssertEqual(actual.song.id, queue[cursor].id)
                    XCTAssertEqual(actual.from, Double(13 + max(0, last)))
                    XCTAssertEqual(actual.to, Double(13 + min(travel, clock)))
                    XCTAssertEqual(actual.secondsLeftAtEnd, Double(max(0, clock - travel)))
                }
                expectedCount += 1
                if !loop { cursor = (cursor + 1) % lengths.count }
            }
            XCTAssertEqual(projection.count, expectedCount)
        }
    }

    func testGridAndMapMemoryAreBounded() {
        let now = Date(timeIntervalSince1970: 1000)
        var b = StreetBook(plays: StreetBook.samples(now: now))
        XCTAssertEqual(Set(b.plays.map(\.song.id)).count, 5)
        XCTAssertTrue(b.plays.allSatisfy { $0.demo && $0.points.count >= 2 })
        for i in 0...350 {
            b.record(street: "Street \(i)", song: Song.drive[0], demo: false, points: [Pin(Double(i), 0)], now: now)
        }
        XCTAssertEqual(b.plays.count, StreetBook.maxEntries)
        XCTAssertEqual(b.plays.first?.street, "Street 350")
        for i in 0...1000 {
            b.record(street: "Street 350", song: Song.drive[0], demo: false, points: [Pin(0,Double(i))], now: now)
        }
        XCTAssertEqual(b.plays.first?.points.last, Pin(0,1000))
        XCTAssertLessThanOrEqual(b.plays.first!.points.count, 256)
        XCTAssertEqual(b.plays[0].count, 1)
    }

    func testPathSamplesDoNotLoseDistance() {
        for route in London.favourites.joined() {
            var length = 0.0
            for t in stride(from: 0.0, to: route.duration, by: 31.77) {
                length += PathLine(route.shape(from: t, to: t + 31.77)).length
            }
            XCTAssertEqual(length, route.line.length, accuracy: 0.001)
        }
    }

    func testLiveDirectionsAndUnits() {
        XCTAssertEqual(Maneuver.from(instruction: "Turn slightly left after the park"), .slightLeft)
        XCTAssertEqual(Maneuver.from(instruction: "At the roundabout, turn right"), .roundabout)
        XCTAssertEqual(Maneuver.from(instruction: "Make a U-turn"), .uTurn)
        XCTAssertEqual(Maneuver.from(instruction: "You have arrived at your destination"), .finish)
        XCTAssertEqual(Measures.metric.speed(10), "36")
        XCTAssertEqual(Measures.imperial.speed(10), "22")
        XCTAssertEqual(Measures.metric.distance(223), "220 m")
        XCTAssertEqual(Copy.minutes(60), 1)
        XCTAssertEqual(Copy.minutes(61), 2)
        XCTAssertEqual(Copy.remaining(66), "1 min 6 sec left")
        XCTAssertEqual(Copy.songs(1), "1 song")
    }

    func testParallelRoadAndCrossingPreferContinuity() {
        let p = PathLine([Pin(0,0), Pin(100,100), Pin(100,0), Pin(0,100)])
        let first = p.nearest(Pin(50,50), hint: 0.19, tolerance: 16)
        let last = p.nearest(Pin(50,50), hint: 0.82, tolerance: 16)
        XCTAssertLessThan(first.fraction, 0.25)
        XCTAssertGreaterThan(last.fraction, 0.75)
        let different = p.nearest(Pin(4,95), hint: 0.19, tolerance: 16)
        XCTAssertGreaterThan(different.fraction, 0.9)
    }

    func testPausedPlaybackIsNotAnAdditionalListen() {
        var b = StreetBook()
        b.record(street: "Canal Street", song: Song.drive[1], demo: false, points: [.zero])
        b.gap()
        b.record(street: "Canal Street", song: Song.drive[1], demo: false, points: [Pin(250, 250)])
        XCTAssertEqual(b.plays[0].points, [Pin(250, 250)])
        XCTAssertEqual(b.plays[0].count, 1)
        b.markSongChange()
        b.record(street: "Canal Street", song: Song.drive[1], demo: false, points: [Pin(320, 300)])
        XCTAssertEqual(b.plays[0].count, 2)
    }
}
