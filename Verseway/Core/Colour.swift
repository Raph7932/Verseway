import Foundation

/// Pick a representative hue, favouring repeated colourful pixels over white text and dark edges.
/// Input is a small RGBA thumbnail with premultiplied alpha. Monochrome art uses the queue palette.
enum AlbumColour {
    static func rgb(_ bytes: [UInt8]) -> Int? {
        var votes = [Double](repeating: 0, count: 24)
        var mass = 0.0
        for i in stride(from: 0, to: bytes.count - 3, by: 4) where bytes[i + 3] > 200 {
            let r = Double(bytes[i]) / 255, g = Double(bytes[i+1]) / 255, b = Double(bytes[i+2]) / 255
            let high = max(r,g,b), low = min(r,g,b)
            let range = high - low
            guard high > 0.14, range > 0.085, range / high > 0.20 else { continue }
            let sector: Double
            if high == r { sector = (g - b) / range + (g < b ? 6 : 0) }
            else if high == g { sector = (b - r) / range + 2 }
            else { sector = (r - g) / range + 4 }
            let bin = Int((sector * 4).rounded()) % 24
            let weight = range * (0.5 + high / 2)
            votes[bin] += weight
            votes[(bin + 1) % 24] += weight * 0.38
            votes[(bin + 23) % 24] += weight * 0.38
            mass += weight
        }
        guard mass >= Double(max(1, bytes.count / 4)) * 0.018,
              let bin = votes.indices.max(by: { votes[$0] < votes[$1] }) else { return nil }
        let sector = Double(bin) / 4
        let high: Double
        switch bin {
        case 3...5: high = 0.78
        case 6...11: high = 0.69
        case 12...13: high = 0.74
        default: high = 0.94
        }
        let low = high * 0.11, span = high - low
        let diff = span * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1)) + low
        let channels: [Double]
        switch Int(sector) {
        case 0: channels = [high, diff, low]
        case 1: channels = [diff, high, low]
        case 2: channels = [low, high, diff]
        case 3: channels = [low, diff, high]
        case 4: channels = [diff, low, high]
        default: channels = [high, low, diff]
        }
        return channels.reduce(0) { ($0 << 8) | Int(($1 * 255).rounded()) }
    }
}
