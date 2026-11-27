import SwiftUI

struct BigPictureView: View {
    @EnvironmentObject var store: GameStore
    let games: [Game]
    let onExit: () -> Void

    @State private var index = 0
    @FocusState private var focused: Bool
    @ObservedObject private var pad = Gamepad.shared

    private var hintText: String {
        let l = pad.labels
        return pad.connected
            ? String(localized: "◀ ▶ navegar   ·   \(l.confirm) jogar   ·   \(l.x) favoritar   ·   \(l.lb)/\(l.rb) pular 5   ·   \(l.back) sair")
            : String(localized: "◀ ▶ navegar   ·   Enter jogar   ·   Esc sair")
    }

    private var selected: Game? { games.indices.contains(index) ? games[index] : nil }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let g = selected {
                CoverView(game: g).scaledToFill().blur(radius: 60).opacity(0.35).ignoresSafeArea()
            }
            VStack(spacing: 28) {
                Spacer()
                carousel
                if let g = selected { info(g) }
                Spacer()
                Text(hintText)
                    .font(.callout).foregroundStyle(.white.opacity(0.6)).padding(.bottom, 24)
            }
        }
        .focusable().focused($focused).focusEffectDisabled()
        .onKeyPress(.leftArrow) { move(-1); return .handled }
        .onKeyPress(.rightArrow) { move(1); return .handled }
        .onKeyPress(.return) { playSelected(); return .handled }
        .onKeyPress(.escape) { onExit(); return .handled }
        .onAppear {
            focused = true
            Gamepad.shared.push("bigpicture", PadHandler(
                move: { d in if d == .left { move(-1) } else if d == .right { move(1) } },
                select: { playSelected() },
                back: { onExit() },
                x: { if let g = selected { store.toggleFavorite(g) } },
                shoulder: { move($0 * 5) }))
        }
        .onDisappear { Gamepad.shared.remove("bigpicture") }
    }

    private var carousel: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 28) {
                    ForEach(Array(games.enumerated()), id: \.element.id) { i, g in
                        CoverView(game: g)
                            .frame(width: 340, height: 160)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: i == index ? 4 : 0))
                            .scaleEffect(i == index ? 1.18 : 0.92)
                            .opacity(i == index ? 1 : 0.6)
                            .animation(.easeOut(duration: 0.18), value: index)
                            .id(g.id)
                            .onTapGesture { if i == index { playSelected() } else { index = i } }
                    }
                }
                .padding(.horizontal, 400).padding(.vertical, 40)
            }
            .onChange(of: index) { _, i in
                if games.indices.contains(i) { withAnimation { proxy.scrollTo(games[i].id, anchor: .center) } }
            }
        }
        .frame(height: 260)
    }

    private func info(_ g: Game) -> some View {
        VStack(spacing: 6) {
            Text(g.name).font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
            Text([store.isRunning(g) ? String(localized: "Jogando agora") : nil, g.status?.label, g.playTimeText, g.lastPlayedText]
                .compactMap { $0 }.joined(separator: " · "))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private func move(_ d: Int) { index = min(max(index + d, 0), max(games.count - 1, 0)) }
    private func playSelected() { if let g = selected { store.play(g) } }
}
