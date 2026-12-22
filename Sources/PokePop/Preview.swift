#if DEBUG
import SwiftUI
import PetCore

private let scenes: [(String, Mood, Int)] = [
    ("Idle", .idle, 24), ("Thinking", .working(.thinking), 80),
    ("Editing", .working(.editing), 36), ("Running", .working(.running), 64),
    ("Searching", .working(.searching), 60), ("Needs approval", .approval, 36),
    ("Error", .failed, 24), ("Celebrating", .celebrating, 36), ("Asleep", .asleep, 36)
]

private struct PreviewFrame: View {
    let label: String
    let mood: Mood
    let time: Double
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("PokePop").font(.system(size: 22, weight: .bold, design: .rounded))
                Spacer()
                Text(label).font(.system(size: 17, weight: .semibold))
            }.padding(.horizontal, 14)
            LazyVGrid(columns: [.init(.fixed(272)), .init(.fixed(272))], spacing: 10) {
                ForEach(Catalog.featured) { c in
                    VStack(spacing: 0) {
                        CreatureView(who: c, mood: mood, time: time)
                        Text(c.name).font(.system(size: 15, weight: .semibold, design: .rounded)).padding(.bottom, 10)
                    }
                    .background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 18))
                }
            }
            Text("SpriteCollab  ·  CHUNSOFT  ·  Emboarger").font(.caption).foregroundStyle(.secondary)
        }
        .foregroundStyle(Ink.line).frame(width: 552).padding(16)
        .background(Color(red: 0.86, green: 0.92, blue: 0.95)).environment(\.colorScheme, .light)
    }
}

@MainActor func preview(_ directory: String) {
    var index = 0
    for (label, mood, count) in scenes {
        for i in 0..<count {
            autoreleasepool {
                let view = PreviewFrame(label: label, mood: mood, time: Double(i) / 20)
                write(view, to: directory + String(format: "/%04d.png", index))
            }
            index += 1
        }
    }
}

@MainActor func checkArt() {
    var failures = 0
    let moods = scenes.map(\.1) + [.question, .done]
    for c in Catalog.all {
        autoreleasepool {
            let art = SpriteArt.load(c)
            for mood in moods {
                for t in [0.0, 1.3, 3.0] {
                    let m = SpriteMotion(mood, elapsed: t)
                    let frame = c.hasSprite ? art.fullBody(m) : art.frame(m, expression: mood.localArt.portrait)
                    if frame == nil {
                        print("Missing: \(c.description) \(mood)")
                        failures += 1
                        return
                    }
                }
            }
        }
    }
    print("Checked \(Catalog.all.count) entries across \(moods.count) moods, \(failures) missing.")
    if failures > 0 || Catalog.all.isEmpty { exit(1) }
}
#endif
