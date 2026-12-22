import SwiftUI
import CoreText

enum Dialogue {
    private static let registered: Bool = {
        guard let url = Bundle.module.url(forResource: "PixelifySans", withExtension: "ttf", subdirectory: "Fonts") else { return false }
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    static func title(_ size: CGFloat) -> Font {
        registered ? .custom("PixelifySans-Regular", fixedSize: size).weight(.medium) :
            .system(size: size, weight: .bold, design: .rounded)
    }
}

enum DialogueSkin: String, CaseIterable {
    case white = "Pure White"
    case kanto = "Kanto"
    case hoenn = "Hoenn"
    case sinnoh = "Sinnoh"
    case unova = "Unova"
    case alola = "Alola"
    case galar = "Galar"
    case paldea = "Paldea"

    var hasNameplate: Bool { self == .alola || self == .galar || self == .paldea }
}

private struct AboveKey: EnvironmentKey { static let defaultValue = true }

private struct SkinKey: EnvironmentKey {
    static let defaultValue = DialogueSkin.white
}

extension EnvironmentValues {
    var cardAbovePet: Bool {
        get { self[AboveKey.self] }
        set { self[AboveKey.self] = newValue }
    }
    var dialogueSkin: DialogueSkin {
        get { self[SkinKey.self] }
        set { self[SkinKey.self] = newValue }
    }
}

/// Draw outside the card only for the speech tail and corner studs.
private struct DialogueBackground: View {
    let skin: DialogueSkin
    let abovePet: Bool

    var body: some View {
        let margin: CGFloat = 19
        Canvas { context, size in
            context.translateBy(x: margin, y: margin)
            let w = size.width - margin * 2, h = size.height - margin * 2
            let box = CGRect(x: 0, y: 0, width: w, height: h)
            let ink = Color(red: 0.09, green: 0.12, blue: 0.19)
            let blue = Color(red: 0.23, green: 0.52, blue: 0.78)
            func tile(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ color: Color) {
                context.fill(Path(CGRect(x: x, y: y, width: dx, height: dy)), with: .color(color))
            }
            func panel(_ path: Path, _ border: Color, _ width: CGFloat = 1) {
                context.fill(path, with: .color(.white))
                context.stroke(path, with: .color(border), lineWidth: width)
            }
            func arrow(_ x: CGFloat, _ y: CGFloat, _ color: Color) {
                for i in 0..<3 {
                    let n = CGFloat(i)
                    tile(x-4+n, y+n*2, 8-2*n, 2, color)
                }
                tile(x-1, y+6, 2, 1, color)
            }
            switch skin {
            case .white:
                panel(Path(roundedRect: box, cornerRadius: 9), blue.opacity(0.52))
            case .kanto:
                panel(Path(box), ink, 1.5)
                context.stroke(Path(box.insetBy(dx: 3, dy: 3)), with: .color(ink), lineWidth: 1)
                for x in [1.5, w-1.5] {
                    for y in [1.5, h-1.5] {
                        tile(x-3, y-5, 6, 10, ink)
                        tile(x-5, y-3, 10, 6, ink)
                        tile(x-2, y-3.5, 4, 7, .white)
                        tile(x-3.5, y-2, 7, 4, .white)
                        tile(x-4, y-0.5, 8, 1, ink)
                        tile(x-1.5, y-1.5, 3, 3, ink)
                        tile(x-0.5, y-0.5, 1, 1, .white)
                    }
                }
            case .hoenn:
                // Layer pixel steps rather than smoothing the corners.
                func stepped(_ inset: CGFloat, _ color: Color) {
                    let d = 2*inset
                    tile(inset+7, inset, w-d-14, h-d, color)
                    tile(inset+3, inset+1, w-d-6, h-d-2, color)
                    tile(inset+1, inset+3, w-d-2, h-d-6, color)
                    tile(inset, inset+7, w-d, h-d-14, color)
                }
                stepped(0, blue)
                stepped(1, Color(red: 0.60, green: 0.84, blue: 1))
                stepped(3, .white)
                arrow(w-19, h-10, Color(red: 0.91, green: 0.21, blue: 0.26))
            case .sinnoh:
                let bronze = Color(red: 0.56, green: 0.35, blue: 0.23)
                panel(Path(roundedRect: box, cornerRadius: 3), ink, 1.5)
                tile(2, 2, 4, h-4, bronze)
                tile(6, 2, 2, h-4, bronze.opacity(0.3))
                tile(w-16, 2, 2, h-4, bronze.opacity(0.3))
                tile(w-14, 2, 12, h-4, bronze)
                arrow(w-8, h-14, .white)
            case .unova:
                if !abovePet {
                    context.translateBy(x: 0, y: h)
                    context.scaleBy(x: 1, y: -1)
                }
                // The 272-point pet and variable-width card share a trailing edge.
                let tip = w - 136
                var bubble = Path()
                bubble.move(to: CGPoint(x: 8, y: h))
                bubble.addLine(to: CGPoint(x: tip-16, y: h))
                bubble.addLine(to: CGPoint(x: tip, y: h+16))
                bubble.addLine(to: CGPoint(x: tip-3, y: h))
                bubble.addArc(tangent1End: .init(x: w, y: h), tangent2End: .init(x: w, y: 0), radius: 8)
                bubble.addArc(tangent1End: .init(x: w, y: 0), tangent2End: .zero, radius: 8)
                bubble.addArc(tangent1End: .zero, tangent2End: .init(x: 0, y: h), radius: 8)
                bubble.addArc(tangent1End: .init(x: 0, y: h), tangent2End: .init(x: w, y: h), radius: 8)
                bubble.closeSubpath()
                panel(bubble, ink, 1.25)
            case .alola:
                // The shoulders bow outward, leaving straight sides for long requests.
                let r = min(24, h/2)
                var path = Path()
                path.move(to: .init(x: 0, y: r))
                path.addQuadCurve(to: .init(x: 48, y: 0), control: .zero)
                path.addLine(to: .init(x: w-48, y: 0))
                path.addQuadCurve(to: .init(x: w, y: r), control: .init(x: w, y: 0))
                path.addLine(to: .init(x: w, y: h-r))
                path.addQuadCurve(to: .init(x: w-48, y: h), control: .init(x: w, y: h))
                path.addLine(to: .init(x: 48, y: h))
                path.addQuadCurve(to: .init(x: 0, y: h-r), control: .init(x: 0, y: h))
                path.closeSubpath()
                panel(path, Color(red: 0.05, green: 0.45, blue: 0.60), 1.5)
            case .galar:
                let pill = Path(roundedRect: box, cornerRadius: min(26, h/2))
                panel(pill, ink.opacity(0.22))
                context.clip(to: pill)
                for x in [CGFloat(0), w-12] {
                    var slash = Path()
                    slash.addLines([.init(x: x+12, y: 0), .init(x: x+20, y: 0),
                                    .init(x: x, y: h), .init(x: x-8, y: h)])
                    context.fill(slash, with: .color(blue.opacity(0.13)))
                }
            case .paldea:
                panel(Path(roundedRect: box, cornerRadius: 3), blue.opacity(0.45), 2)
                let gold = Color(red: 1, green: 0.73, blue: 0.02)
                tile(7, 0, 3, 18, gold)
                tile(w-10, h-18, 3, 18, gold)
            }
        }
        .padding(-margin)
        .allowsHitTesting(false)
    }
}

private struct Nameplate: View {
    let skin: DialogueSkin
    let text: String

    var body: some View {
        let tropical = skin == .alola
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .lineLimit(1).truncationMode(.middle)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minWidth: 78).frame(height: 20)
            .background {
                let shape = RoundedRectangle(cornerRadius: tropical ? 8 : 2)
                shape.fill(tropical ? Color(red: 0.04, green: 0.37, blue: 0.59) :
                            skin == .galar ? .black : Color(red: 0.08, green: 0.15, blue: 0.30))
                if tropical { shape.strokeBorder(.cyan.opacity(0.65), lineWidth: 2) }
            }
            .padding(.leading, skin == .paldea ? 0 : 10)
            .padding(.trailing, 20)
            .offset(y: -11)
    }
}

struct Card<Content: View>: View {
    @Environment(\.dialogueSkin) private var skin
    @Environment(\.cardAbovePet) private var abovePet
    var width: CGFloat = 300
    var speaker: String
    @ViewBuilder var content: Content

    var body: some View {
        content
            .font(.system(size: 13))
            .padding(.horizontal, skin == .galar || skin == .alola ? 20 : 14)
            .padding(.trailing, skin == .sinnoh ? 8 : 0)
            .padding(.top, skin.hasNameplate ? 14 : 11)
            .padding(.bottom, 11)
            .frame(width: width, alignment: .leading)
            .background(DialogueBackground(skin: skin, abovePet: abovePet))
            .overlay(alignment: .topLeading) {
                if skin.hasNameplate { Nameplate(skin: skin, text: speaker) }
            }
            .padding(.top, skin.hasNameplate ? 11 : 0)
            .foregroundStyle(Color(red: 0.10, green: 0.17, blue: 0.26))
            .environment(\.colorScheme, .light)
    }
}

struct MenuChoice: View {
    let title: String
    var primary = false
    let action: () -> Void
    @Environment(\.dialogueSkin) private var skin
    @State private var hovered = false

    private var accent: Color {
        switch skin {
        case .kanto, .galar: Color(red: 0.12, green: 0.18, blue: 0.29)
        case .sinnoh: Color(red: 0.51, green: 0.31, blue: 0.20)
        case .alola: Color(red: 0.02, green: 0.39, blue: 0.51)
        case .paldea: Color(red: 0.12, green: 0.22, blue: 0.45)
        default: Color(red: 0.10, green: 0.37, blue: 0.78)
        }
    }

    private var radius: CGFloat {
        switch skin {
        case .kanto, .sinnoh, .paldea: 3
        case .alola, .galar: 14
        default: 7
        }
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: primary ? .semibold : .medium))
                .lineLimit(1).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, minHeight: 30)
                .foregroundStyle(primary ? Color.white : hovered ? accent : Color.primary)
                .background {
                    if primary {
                        RoundedRectangle(cornerRadius: radius)
                            .fill(accent).brightness(hovered ? -0.08 : 0)
                            .padding(.vertical, 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
