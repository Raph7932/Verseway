import UIKit

/// Vector artwork for the self-contained demo. No map tiles or real street geometry are bundled.
struct LondonPainter {
    let ctx: CGContext
    let lens: Lens
    let dark: Bool
    let bounds: CGRect

    private static let riverside = [Pin(-4700, 3300), Pin(-870, 2320), Pin(-275, 2024), Pin(42, 1910),
                                    London.cafe.last!, London.cafe[1], London.fork]
        + Array(London.bank.reversed().dropFirst()) + [Pin(2370, 1446), Pin(3100, 1428), Pin(7100, 1348)]
    private static let mainRoads: [Avenue] = [
        Avenue("Chelsea Embankment", riverside),
        Avenue("Chelsea Bridge", [Pin(2360, 3480), Pin(2214, 2230), London.origin, London.bridge,
                                  Pin(1995, 1090), Pin(1810, 620), Pin(1580, -700)]),
        Avenue("King’s Road", [Pin(-1300, 2216), Pin(-285, 1620), Pin(150, 1416), London.king]
                + Array(London.office.dropFirst()) + [Pin(1490, 630), Pin(1790, 490), Pin(2232, 207), Pin(4000, -820)]),
        Avenue("Fulham Road", [Pin(-1300, 1680), Pin(-300, 1260), Pin(429, 930), Pin(1035, 632), Pin(1480, 395), Pin(2900,-540)]),
        Avenue("Brompton Road", [Pin(-1420, 999), Pin(130, 345), Pin(802, 70), Pin(2390, -505)]),
        Avenue("Royal Hospital Road", [Pin(-115, 1826), Pin(350, 1380), Pin(575, 1260), Pin(1090, 1168),
                                       Pin(1368, 1056), Pin(1730, 1200), London.bridge]),
        Avenue("Oakley Street", London.bend + Array(London.garden[1...3])),
        Avenue("Beaufort Street", Array(London.beaufort[1...3]) + [Pin(220, 1125), Pin(-120, 430), Pin(-1100,-1550)]),
        Avenue("Sloane Avenue", [Pin(1790, 490), Pin(1510, 198), Pin(1190, -370), Pin(710, -1460)]),
        Avenue("Battersea Bridge", [Pin(520,1780), Pin(585,2097), Pin(700,2460), Pin(1010,3020)]),
        Avenue("Battersea Park Road", [Pin(-1320,3390), Pin(560,2780), Pin(1710,2510), Pin(2260,2450), Pin(3100,2060)]),
        Avenue("Grosvenor Road", [Pin(1330, 3870), Pin(1100, 2890), Pin(1040, 2620), Pin(941, 2035), London.fork]),
        Avenue("Pimlico Road", [Pin(1368,1056), Pin(1560,899), Pin(1980,812), Pin(2300,695), Pin(4310,241)]),
        Avenue("Sydney Street", Array(London.garden[3...6]) + [Pin(155, 425), Pin(-35, 35), Pin(-420, -797)])
    ]
    private static let sideRoads: [Avenue] = {
        var values = London.grid
        for i in -18...16 {
            let y = Double(i) * 168
            values.append(Avenue("", [Pin(-4000, y + 520), Pin(-405, y - 766), Pin(1090, y - 1410), Pin(4500, y - 2175)]))
            values.append(Avenue("", [Pin(-2000, y + 4535), Pin(1050, y + 3800), Pin(3000, y + 3100), Pin(5200, y + 2390)]))
            let x = Double(i) * 176
            values.append(Avenue("", [Pin(x - 1110, -1600), Pin(x - 270, 20), Pin(x + 30, 670), Pin(x + 510, 1580)]))
            values.append(Avenue("", [Pin(x + 300, 1750), Pin(x + 606, 2740), Pin(x + 895, 3950)]))
        }
        values += [
            Avenue("Cheyne Walk", Array(London.beaufort[3...4])),
            Avenue("Cranley Place", [Pin(-108,468), Pin(368,530), Pin(625,368)]),
            Avenue("Swan Walk", [Pin(1270,1618), Pin(1155,1344), Pin(1090,1168)]),
            Avenue("Royal Avenue", [Pin(1368,1056), Pin(1130,849), Pin(962,525)]),
            Avenue("Tite Street", [Pin(1590,1563), Pin(1490,1300), Pin(1368,1056)]),
            Avenue("Ormonde Gate", [Pin(222,1357), Pin(374,1622), Pin(465,1792)]),
            Avenue("Rose Lane", [Pin(380,1812), Pin(285,1635), Pin(129,1412)])
        ]
        return values
    }()
    private static let homeRoad = Avenue("Onslow Gardens", [Pin(-760,1110), London.house, Pin(258,618), Pin(912,287)])
    private static let labels = (mainRoads + [homeRoad] + London.grid).map { ($0.name, PathLine($0.points)) }
    private static let parks = [
        [Pin(968,2000), Pin(2085,1780), Pin(2178,2380), Pin(1760,2444), Pin(1110,2560)],
        [Pin(1220,1181), Pin(1363,1098), Pin(1712,1230), Pin(2000,1450), Pin(1620,1516), Pin(1502,1292)],
        [Pin(637,1014), Pin(773,949), Pin(824,1024), Pin(688,1091)],
        [Pin(143,563), Pin(223,516), Pin(265,593), Pin(177,640)],
        [Pin(124,689), Pin(193,656), Pin(214,725), Pin(157,746)],
        [Pin(1012,1295), Pin(1120,1274), Pin(1240,1590), Pin(1156,1612)],
        [Pin(2550,640), Pin(3210,470), Pin(3640,942), Pin(2810,1160)],
        [Pin(-910,780), Pin(-335,520), Pin(-181,880), Pin(-780,1165)]
    ]
    private static let greens: [[Pin]] = {
        var out: [[Pin]] = []
        for i in 0..<324 {
            let x = Double((i * 821 + 133) % 4100) - 1000
            let y = Double((i * 1307 + 3) % 3700) - 850
            let wide = Double(i % 13 + 4) * 6
            let h = Double(i * 7 % 56 + 22)
            let a = Pin(x,y)
            let dx = Pin(wide, -wide * 0.41), dy = Pin(h * 0.38, h)
            out.append([a, a + dx, a + dx + dy, a + dy])
        }
        return out
    }()
    private static let districts: [(String, Pin)] = [
        ("CHELSEA", Pin(870, 809)), ("SOUTH KENSINGTON", Pin(337, 268)), ("BELGRAVIA", Pin(2100, 550)),
        ("BATTERSEA", Pin(692, 2460)), ("PIMLICO", Pin(2590, 1100))
    ]

    func draw() {
        func paint(_ light: Int, _ dim: Int) -> UIColor { UIColor(rgb: dark ? dim : light) }
        let s = lens.scale
        let park = paint(0xC1E6AC, 0x24483B)
        let lawn = paint(0xD0EAC2, 0x2E5344)
        let block = paint(0xEFECE3, 0x262930)
        let river = paint(0x88CFEF, 0x164561)
        let edge = paint(0xDAD6CE, 0x191B21)
        let way = paint(0xFFFEFB, 0x3A3D46)
        let major = paint(0xFFEAAC, 0x78654C)
        let border = paint(0xD6BD86, 0x483D35)
        let lineWidth = (s * 12).clamped(2.8, 16)
        let majorWidth = (s * 21).clamped(5.6, 29)
        let canvas = bounds.insetBy(dx: -50, dy: -50)
        func visible(_ points: [CGPoint]) -> Bool {
            var left = CGFloat.infinity, right = -CGFloat.infinity, top = CGFloat.infinity, bottom = -CGFloat.infinity
            for p in points {
                left = min(left, p.x); right = max(right, p.x)
                top = min(top, p.y); bottom = max(bottom, p.y)
            }
            return !(right < canvas.minX || left > canvas.maxX || bottom < canvas.minY || top > canvas.maxY)
        }
        func screen(_ points: [Pin]) -> [CGPoint] { points.map(lens.project) }
        ctx.saveGState()
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.setFillColor(block.cgColor)
        ctx.fill(bounds)
        if s > 0.27 {
            let p = lens.world(CGPoint(x: bounds.midX, y: bounds.midY))
            let unit = 72.0
            let columns = Int((bounds.width + bounds.height) / (s * unit * 2)) + 1
            let origin = p.rotated(by: 0.39)
            let ax = Int(origin.x / unit), ay = Int(origin.y / unit)
            let facade = paint(0xE7E3D9, 0x2D3038)
            for x in (ax - columns)...(ax + columns) {
                for y in (ay - columns)...(ay + columns) where (x + y * 3) % 5 != 0 {
                    let a = Pin(Double(x) * unit, Double(y) * unit)
                    let width = 39.0 + Double(abs(x * y) % 19)
                    let plot = [a, a + Pin(width, 0), a + Pin(width, 26), a + Pin(0,26)]
                    let points = plot.map { lens.project($0.rotated(by: -0.39)) }
                    if visible(points) { ctx.shape(points, color: facade) }
                }
            }
        }
        for lawnShape in Self.greens {
            let points = screen(lawnShape)
            if visible(points) { ctx.shape(points, color: lawn) }
        }
        let side = Self.sideRoads.map { screen($0.points) }.filter(visible)
        for road in side { ctx.road(road, edge, lineWidth + 1.1) }
        for road in side { ctx.road(road, way, lineWidth) }
        for parcel in Self.parks { ctx.shape(screen(parcel), color: park) }
        let trail = paint(0xA6D294, 0x305F4C)
        let pathLines = [
            [Pin(1100,2020),Pin(1200,2245),Pin(1410,2320),Pin(1520,2440)],
            [Pin(1100,2020),Pin(2020,1840),Pin(2110,2320),Pin(1190,2490),Pin(1100,2020)],
            [Pin(1660,1912),Pin(1650,2100),Pin(1960,2350)],
            [Pin(1340,1168),Pin(1425,1270),Pin(1770,1405),Pin(1850,1460)],
            [Pin(1580,1270),Pin(1630,1380),Pin(1550,1360),Pin(1700,1470)]
        ]
        for road in pathLines { ctx.road(screen(road), trail, max(1, s * 3.6)) }
        let pond = [Pin(1300,2190),Pin(1380,2180),Pin(1400,2250),Pin(1510,2260),Pin(1660,2180),
                    Pin(1800,2205),Pin(1710,2250),Pin(1650,2248),Pin(1510,2330),Pin(1340,2280)]
        ctx.shape(screen(pond), color: river)
        let north = Self.riverside.map { $0 + Pin(0, 23) }
        let south = Self.riverside.reversed().map { $0 + Pin(28, 282) }
        ctx.shape(screen(north + south), color: river)
        ctx.road(screen(north), paint(0x6ABDE4, 0x11394F), 1)
        let lane = screen(Self.homeRoad.points)
        ctx.road(lane, edge, lineWidth + 1.3)
        ctx.road(lane, way, lineWidth)
        let main = Self.mainRoads.map { screen($0.points) }.filter(visible)
        for road in main { ctx.road(road, border, majorWidth + 1.5) }
        for road in main { ctx.road(road, major, majorWidth) }

        var used: [CGRect] = []
        func label(_ title: String, at p: Pin, angle: Double = 0, font: UIFont, ink: UIColor,
                   outline: UIColor, tracking: Double = 0) {
            let pos = lens.project(p)
            if !bounds.insetBy(dx: -75, dy: -12).contains(pos) { return }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font, .kern: tracking, .foregroundColor: ink,
                .strokeColor: outline, .strokeWidth: -3.5
            ]
            let string = title as NSString
            let size = string.size(withAttributes: attributes)
            var r = (angle - lens.bearing).truncatingRemainder(dividingBy: .pi)
            if r > .pi / 2 { r -= .pi }
            if r < -.pi / 2 { r += .pi }
            let horizontal: CGFloat = CGFloat(abs(cos(r)))
            let vertical: CGFloat = CGFloat(abs(sin(r)))
            let w: CGFloat = size.width * horizontal + size.height * vertical + 6
            let h: CGFloat = size.width * vertical + size.height * horizontal + 5
            let box = CGRect(x: pos.x - w * 0.5, y: pos.y - h * 0.5, width: w, height: h)
            guard !used.contains(where: { $0.intersects(box) }) else { return }
            used.append(box)
            ctx.saveGState()
            ctx.translateBy(x: pos.x, y: pos.y)
            ctx.rotate(by: r)
            string.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2), withAttributes: attributes)
            ctx.restoreGState()
        }
        if s < 0.47 {
            for (name, p) in Self.districts {
                label(name, at: p, angle: lens.bearing, font: .systemFont(ofSize: 11, weight: .semibold),
                      ink: paint(0x74706B, 0xD1CDD8), outline: block, tracking: 1.5)
            }
        }
        label("River Thames", at: Pin(1640, 1692), angle: -0.19, font: .italicSystemFont(ofSize: 12),
              ink: paint(0x206792, 0xA1D7FF), outline: river)
        for (title, p) in [("Battersea Park", Pin(1610,2130)), ("Royal Hospital Chelsea", Pin(1570,1348)),
                           ("St Luke’s Gardens", Pin(720,1014))] {
            if title == "St Luke’s Gardens" && s < 0.5 { continue }
            if title == "Royal Hospital Chelsea" && s < 0.21 { continue }
            label(title, at: p, angle: lens.bearing, font: .systemFont(ofSize: 11.5, weight: .medium),
                  ink: paint(0x468535,0xA2D694), outline: park)
        }
        let roads = Self.labels.prefix(s > 0.29 ? Self.labels.count : Self.mainRoads.count)
        let streetFont = UIFont.systemFont(ofSize: s > 0.35 ? 11.5 : 9.5, weight: .medium)
        let streetInk = paint(0x777064, 0xD9D3CD)
        let streetBackground = paint(0xFEFCF4, 0x2A2B30)
        for (i, entry) in roads.enumerated() {
            let (name, line) = entry
            if line.length * s < 80 { continue }
            let originalCount = used.count
            for f in [0.48,0.21,0.79,0.63,0.12] {
                let pt = line.point(at: f)
                if i > 0 && pt.y > 1820 - 0.165 * pt.x && pt.y < 2160 - 0.165 * pt.x { continue }
                let angle = line.heading(at: f, window: 0.01) - .pi / 2
                label(name, at: pt, angle: angle, font: streetFont, ink: streetInk, outline: streetBackground)
                if used.count > originalCount { break }
            }
        }
        ctx.restoreGState()
    }
}
