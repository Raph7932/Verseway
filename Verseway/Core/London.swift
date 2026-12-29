import Foundation

/// A fictional street plan designed for the demo. Its coordinates never reach Core Location.
enum London {
    static let origin = Pin(2155, 1815)
    static let bridge = Pin(2110, 1470)
    static let fork = Pin(815, 1722)
    static let king = Pin(553, 1188)
    static let house = Pin(161, 667)
    static let bank = [bridge, Pin(1860, 1513), Pin(1590, 1563), Pin(1210, 1640), Pin(966, 1693), fork]
    static let bend = [fork, Pin(651, 1396), king]
    static let beaufort = [fork, Pin(520, 1780), Pin(421, 1551), Pin(350, 1380), Pin(575, 1260), king]
    static let garden = [king, Pin(490, 1080), Pin(409, 965), Pin(429, 930), Pin(361, 796), Pin(330, 747),
                         Pin(258, 618), house]
    static let office = [king, Pin(785, 1054), Pin(1035, 909), Pin(1130, 849)]
    static let cafe = [fork, Pin(520, 1780), Pin(388, 1812)]
    static let library = [Pin(1570, 745), Pin(1360, 642), Pin(1190, 558)]
    // The first turn on this fictional route meets the recorded instrumental hook at 9.9 seconds.
    static let bridgeSeconds = 99.0
    static let common = [
        Leg(street: "Chelsea Bridge", points: [origin, bridge], seconds: bridgeSeconds, move: .left, next: "Chelsea Embankment")
    ]
    static func options(_ place: Int) -> [Journey] {
        var legs = common
        if place == 2 {
            legs += [
                Leg(street: "Chelsea Embankment", points: bank, seconds: 374 - bridgeSeconds, move: .straight, next: "Chelsea Embankment"),
                Leg(street: "Chelsea Embankment", points: cafe, seconds: 106, move: .finish, next: "Rose Café")
            ]
            return [Journey(id: "cafe", title: "Rose Café", address: "Chelsea Embankment", label: "riverside",
                            metres: 2080, legs: legs, demo: true)]
        }

        let branch = place == 1 ? 350.0 : 410.0
        legs.append(Leg(street: "Chelsea Embankment", points: bank, seconds: branch - bridgeSeconds,
                        move: .right, next: "Oakley Street"))
        let direct = legs + [
            Leg(street: "Oakley Street", points: bend, seconds: place == 1 ? 155 : 140,
                move: place == 1 ? .right : .straight, next: place == 1 ? "King’s Road" : "Sydney Street")
        ]
        if place == 1 {
            return [
                Journey(id: "work", title: "Work", address: "King’s Road", label: "fastest", metres: 2820,
                        legs: direct + [Leg(street: "King’s Road", points: office, seconds: 155, move: .finish, next: "Work")],
                        demo: true)
            ]
        }
        let last = [
            Leg(street: "Sydney Street", points: Array(garden[0...3]), seconds: 91,
                move: .slightLeft, next: "Fulham Road"),
            Leg(street: "Fulham Road", points: Array(garden[3...6]), seconds: 99,
                move: .left, next: "Onslow Gardens"),
            Leg(street: "Onslow Gardens", points: Array(garden[6...7]), seconds: 40,
                move: .finish, next: "Home")
        ]
        var scenic = legs
        scenic[1].move = .straight
        scenic[1].next = "Chelsea Embankment"
        scenic += [
            Leg(street: "Chelsea Embankment", points: Array(beaufort[0...1]), seconds: 62,
                move: .right, next: "Beaufort Street"),
            Leg(street: "Beaufort Street", points: Array(beaufort[1...3]), seconds: 101,
                move: .right, next: "Cheyne Walk"),
            Leg(street: "Cheyne Walk", points: Array(beaufort[3...4]), seconds: 71,
                move: .left, next: "Oakley Street"),
            Leg(street: "Oakley Street", points: Array(beaufort[4...5]), seconds: 26,
                move: .straight, next: "Sydney Street")
        ]
        return [
            Journey(id: "home", title: "Home", address: "Onslow Gardens", label: "fastest",
                    metres: 3058, legs: direct + last, demo: true, splitTime: branch),
            Journey(id: "river", title: "Home", address: "Onslow Gardens", label: "the long way",
                    metres: 3541, legs: scenic + last, demo: true, splitTime: branch)
        ]
    }

    static let favourites = [options(0), options(1), options(2)]
    static let home = favourites[0][0]
    static let long = favourites[0][1]
}
