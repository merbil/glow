import AppKit
import SwiftUI

/// The Risograph design: grainy paper, two spot inks (blue and pink) printed slightly off-register.
enum Riso {
    static let paperRGB = HueColor.RGB(r: 0.965, g: 0.945, b: 0.894)
    static let paper = paperRGB.color
    static let blue = Color(red: 0.114, green: 0.247, blue: 0.733)
    static let pink = Color(red: 1, green: 0.282, blue: 0.690)
    /// Text on lit tiles.
    static let ink = Color(red: 0.10, green: 0.10, blue: 0.25)
    static let radius: CGFloat = 3
    static let tileHeight: CGFloat = 70

    static func bold(_ size: CGFloat) -> Font { .custom("Futura-Bold", fixedSize: size) }
    static func medium(_ size: CGFloat) -> Font { .custom("Futura-Medium", fixedSize: size) }

    /// Pink headline with its blue plate peeking out.
    struct Title: View {
        let text: String
        var body: some View {
            ZStack(alignment: .topLeading) {
                Text(text).foregroundStyle(Riso.blue.opacity(0.55)).offset(x: 2, y: 1).accessibilityHidden(true)
                Text(text).foregroundStyle(Riso.pink)
            }
            .font(Riso.bold(28))
            .tracking(-0.5)
        }
    }

    struct DashedRule: View {
        var body: some View {
            Line().stroke(Riso.blue, style: StrokeStyle(lineWidth: 2, dash: [5, 3])).frame(height: 2)
        }
        private struct Line: Shape {
            func path(in rect: CGRect) -> Path {
                Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
            }
        }
    }

    /// Halftone dots for lamps that are off.
    struct DotScreen: View {
        let opacity: Double
        var body: some View {
            Canvas { context, size in
                var dots = Path()
                for y in stride(from: 3.0, to: size.height, by: 6) {
                    for x in stride(from: 3.0, to: size.width, by: 6) {
                        dots.addEllipse(in: CGRect(x: x - 1.1, y: y - 1.1, width: 2.2, height: 2.2))
                    }
                }
                context.fill(dots, with: .color(Riso.blue.opacity(opacity)))
            }
            .accessibilityHidden(true)
        }
    }

    /// Paper grain, from one small repeating noise image.
    struct Grain: View {
        var strength = 1.0
        var body: some View {
            if let image = Riso.noise {
                Image(decorative: image, scale: 2)
                    .resizable(resizingMode: .tile)
                    .opacity(min(1, 0.6 * strength))
                    .allowsHitTesting(false)
            }
        }
    }

    /// Paper with grain as a window background.
    static let paperPattern: NSColor = {
        guard let noise else { return NSColor(paper) }
        let size = NSSize(width: noise.width / 2, height: noise.height / 2)
        return NSColor(patternImage: NSImage(size: size, flipped: false) { rect in
            NSColor(paper).setFill()
            rect.fill()
            NSImage(cgImage: noise, size: size).draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.42)
            return true
        })
    }()

    /// Black specks with random alpha (up to 13%). Seeded, so the paper looks the same every time.
    private static let noise: CGImage? = {
        let side = 256
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<(side * side) {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            pixels[i * 4 + 3] = UInt8(state % 34)
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()
}

/// Paper behind the popover (every page) and the Settings window in the Risograph design; nothing in Boring.
struct DesignBackdrop: ViewModifier {
    let design: DesignSetting
    /// The popover's paper fills its whole window. In the Settings window it must stay below the
    /// title bar: drawn under it, it covers the close button (see `SettingsWindowStyler`).
    var fillsWindow = true

    func body(content: Content) -> some View {
        if design == .risograph {
            content
                .foregroundStyle(Riso.blue, Riso.blue.opacity(0.85), Riso.blue.opacity(0.7))
                .tint(Riso.blue)
                .buttonStyle(RisoButtonStyle())          // buttons with a style of their own keep it
                .background {
                    ZStack { Riso.paper; Riso.Grain(strength: 0.7) }
                        .ignoresSafeArea(edges: fillsWindow ? .all : [])
                }
                .environment(\.colorScheme, .light)
        } else {
            content
        }
    }
}

/// The room switch: the system's own, or a square printed one for Risograph.
struct RoomSwitchStyle: ToggleStyle {
    let riso: Bool

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if riso {
            Button { configuration.isOn.toggle() } label: {
                RoundedRectangle(cornerRadius: 2)
                    .fill(configuration.isOn ? Riso.pink.opacity(0.75) : .clear)
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Riso.blue, lineWidth: 2))
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Rectangle().fill(Riso.blue).frame(width: 10)
                    }
                    .frame(width: 26, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(configuration.isOn ? "On" : "Off")
        } else {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}
