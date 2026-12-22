import SwiftUI
import PetCore

struct CompanionPicker: View {
    static let size = CGSize(width: 640, height: 456)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var selected: Companion
    let choose: (Companion) throws -> Void
    @State private var query = ""

    private var results: [Companion] {
        let matches = query.isEmpty ? Catalog.all : Catalog.find(query, limit: Catalog.all.count)
        return matches
    }

    var body: some View {
        let matches = results
        HStack(spacing: 16) {
            VStack(alignment: .leading) {
                TextField("Name, type, colour or Pokédex number", text: $query)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(matches) { c in
                                Button { selected = c } label: {
                                    HStack {
                                        Text(c.name)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 8).padding(.vertical, 5)
                                    .contentShape(Rectangle())
                                    .background(c == selected ? Color.accentColor.opacity(0.2) : .clear,
                                                in: RoundedRectangle(cornerRadius: 5))
                                }
                                .buttonStyle(.plain)
                            }
                        }.padding(4)
                    }
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        if matches.isEmpty { Text("No matches").foregroundStyle(.secondary) }
                    }
                    .onAppear { proxy.scrollTo(selected.id, anchor: .center) }
                    .onChange(of: query) { focusFirst(matches, proxy) }
                }
            }
            VStack(spacing: 8) {
                TimelineView(.animation(minimumInterval: 0.1, paused: reduceMotion)) { tick in
                    CreatureView(who: selected, mood: .idle, time: tick.date.timeIntervalSinceReferenceDate, still: reduceMotion)
                }
                Text(selected.name).font(.headline)
                Text(selected.id).foregroundStyle(.secondary)
                ScrollView {
                    Text(verbatim: selected.credits(detailed: false)).font(.caption).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.id(selected.id)
                HStack {
                    Button("License") { NSWorkspace.shared.open(Catalog.root.appendingPathComponent("LICENSE.md")) }
                    Spacer()
                    Button("Choose") {
                        do { try choose(selected) } catch { NSApp.presentError(error) }
                    }.keyboardShortcut(.defaultAction).disabled(matches.isEmpty)
                }
            }.frame(width: 272)
        }
        .padding(16).frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func focusFirst(_ matches: [Companion], _ proxy: ScrollViewProxy) {
        guard let first = matches.first else { return }
        selected = first
        proxy.scrollTo(first.id, anchor: .top)
    }
}
