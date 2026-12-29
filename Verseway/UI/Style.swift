import SwiftUI

extension UIColor {
    convenience init(rgb value: Int, alpha: CGFloat = 1) {
        self.init(red: CGFloat((value >> 16) & 255) / 255,
                  green: CGFloat((value >> 8) & 255) / 255,
                  blue: CGFloat(value & 255) / 255, alpha: alpha)
    }
    func scaled(_ factor: CGFloat) -> UIColor {
        var r = CGFloat(0), g = CGFloat(0), b = CGFloat(0), a = CGFloat(0)
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: min(1, r * factor), green: min(1, g * factor), blue: min(1, b * factor), alpha: a)
    }
}

@MainActor extension Song {
    var paint: UIColor {
        if asset == nil, let tone = Covers.shared.swatch(self) { return UIColor(rgb: tone) }
        let palette = [0xFA2354, 0xFF9208, 0x0488FA, 0xAC54E0, 0x00B7A1, 0x30AED8]
        return UIColor(rgb: palette[hue.clamped(0, palette.count - 1)])
    }
    var color: Color { Color(uiColor: paint) }
    var deep: Color { Color(uiColor: paint.scaled(hue == 1 ? 0.65 : 0.74)) }
}

extension Color {
    static let rose = Color(uiColor: UIColor(rgb: 0xF32C50))
    static let roadBlue = Color(uiColor: UIColor(rgb: 0x087DE5))
    static let go = Color(uiColor: UIColor(rgb: 0x25BE54))
    static let stopRed = Color(uiColor: UIColor(rgb: 0xF43631))
    static let ash = Color(uiColor: .secondarySystemFill)
}

struct Artwork: View {
    let song: Song
    var size: CGFloat = 44
    var radius: CGFloat? = nil
    var body: some View {
        Group {
            if let image = Covers.shared.image(song) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [song.color, song.deep], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(Image(systemName: "music.note").font(.system(size: size * 0.48, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95)))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius ?? size * 0.216, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius ?? size * 0.216, style: .continuous)
            .strokeBorder(.black.opacity(0.10), lineWidth: 0.6))
        .accessibilityHidden(true)
    }
}

struct CoverStack: View {
    let entries: [Slice]
    var size: CGFloat = 31
    var body: some View {
        HStack(spacing: -size * 0.22) {
            ForEach(entries.prefix(6)) { slice in
                Artwork(song: slice.song, size: size)
                    .overlay(RoundedRectangle(cornerRadius: size * 0.21, style: .continuous)
                        .stroke(.background, lineWidth: 1.2))
                    .zIndex(Double(slice.id))
            }
            if entries.count > 6 {
                Image(systemName: "ellipsis").font(.caption.bold()).padding(.leading, 12)
            }
        }
        .accessibilityHidden(true)
    }
}

struct Press: ButtonStyle {
    var scale: CGFloat = 0.96
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduced ? scale : 1)
            .opacity(configuration.isPressed ? 0.64 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct ControlIcon: View {
    let symbol: String
    let label: String
    var tint: Color = .primary
    var size: CGFloat = 19
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint).frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }.buttonStyle(Press()).accessibilityLabel(label)
    }
}

struct DismissButton: View {
    var label = "Close"
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 14, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(.tertiary, in: Circle()).frame(width: 44, height: 44)
        }.accessibilityLabel(label).buttonStyle(Press())
    }
}

struct CapsuleAction: View {
    let name: String
    var tint: Color = .rose
    var text: Color = .white
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(name).font(.headline).foregroundStyle(text)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(tint, in: Capsule())
        }.buttonStyle(Press())
    }
}

extension View {
    func floatSurface(_ radius: CGFloat = 26) -> some View {
        self.background(.regularMaterial)
            .background(Color(uiColor: .systemBackground).opacity(0.66))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.white.opacity(0.48), lineWidth: 0.8).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.115), radius: 14, y: 5)
            .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
    }
    func inkSurface(_ radius: CGFloat = 26) -> some View {
        self.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.white.opacity(0.19), lineWidth: 0.8).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.16), radius: 12, y: 6)
    }
    func grabber(_ tint: Color = .secondary) -> some View {
        self.overlay(alignment: .top) {
            Capsule().fill(tint.opacity(0.32)).frame(width: 38, height: 5).padding(.top, 7)
                .accessibilityHidden(true).allowsHitTesting(false)
        }
    }
}
