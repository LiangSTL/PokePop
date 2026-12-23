import SwiftUI
import PetCore

enum Ink {
    static let line = Color(red: 0.12, green: 0.17, blue: 0.20)
    static let lamp = Color(red: 0.96, green: 0.70, blue: 0.26)
}

struct CreatureView: View {
    static let height: CGFloat = 176
    /// The sprite sits this far above the bottom of its frame.
    static let lift: CGFloat = 12

    /// How far the top of a companion reaches above the bottom of its frame, in the moods that move it most.
    static func top(of who: Companion) -> CGFloat {
        if let t = tops[who.id] { return t }
        let art = SpriteArt.load(who)
        var top: CGFloat = 0
        for mood in who.isEgg ? [Mood.idle] : [.idle, .approval, .celebrating, .working(.running), .question, .done] {
            // Every routine of the mood, so a hop late in the loop is not cut off.
            for t in stride(from: 0.0, to: who.isEgg ? 1.6 : SpriteMotion.period(mood), by: 0.1) {
                let motion = SpriteMotion(mood, elapsed: t, lively: !who.isEgg)
                if let f = art.frame(motion, expression: mood.localArt.portrait) { top = max(top, lift - f.dy + f.height) }
            }
        }
        let result = top == 0 ? height : min(height, top)
        tops[who.id] = result
        return result
    }
    @MainActor private static var tops: [String: CGFloat] = [:]

    let who: Companion
    let mood: Mood
    let time: Double
    var still = false

    private var symbol: String? {
        switch mood {
        case .working(.thinking): "ellipsis"
        case .working(.editing): "chevron.left.forwardslash.chevron.right"
        case .working(.searching): "magnifyingglass"
        case .working(.running): "terminal"
        case .approval: "exclamationmark"
        case .question: "questionmark"
        case .failed: "xmark"
        case .celebrating: "sparkles"
        case .done: "checkmark"
        case .asleep: "zzz"
        case .idle: nil
        }
    }

    var body: some View {
        // An egg only rocks gently; the jumping animations would lift it off the ground.
        let motion = SpriteMotion(who.isEgg ? .idle : mood, elapsed: time, still: still, lively: !who.isEgg)
        let art = SpriteArt.load(who)
        ZStack(alignment: .bottom) {
            if let frame = art.frame(motion, expression: mood.localArt.portrait) {
                Ellipse().fill(.black.opacity(0.16))
                    .frame(width: max(44, 88 + frame.dy * 0.45), height: 10)
                    .offset(x: motion.x + frame.dx, y: -7)
                Image(decorative: frame.pixels(), scale: 2)
                    .interpolation(.none)
                    .offset(x: motion.x + frame.dx, y: frame.dy - Self.lift)
            } else {
                Text("\(who.name) · Missing art").padding(8).background(.regularMaterial, in: Capsule())
            }
            if mood == .celebrating {
                ForEach(0..<8, id: \.self) { i in
                    let phase = ((still ? 0 : time) + Double(i) / 8).truncatingRemainder(dividingBy: 1)
                    let side = i.isMultiple(of: 2) ? -1.0 : 1.0
                    Rectangle().fill([Ink.lamp, Color.mint, .pink, .cyan][i % 4])
                        .frame(width: 6, height: 6)
                        .offset(x: side * (60 + 44 * phase).rounded(), y: -(28 + 108 * sin(.pi * phase)).rounded())
                }
            }
        }
        .frame(width: 272, height: 176, alignment: .bottom)
    }
}
