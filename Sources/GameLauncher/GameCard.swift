import SwiftUI
import AppKit

/// A capa do jogo: imagem escolhida > capa da Steam > ícone do app > letra colorida.
struct CoverView: View {
    let game: Game
    @ObservedObject private var store = GameStore.shared

    var body: some View {
        content
            .saturation(store.isMissing(game) ? 0 : 1)
            .opacity(store.isMissing(game) ? 0.45 : 1)
    }

    @ViewBuilder private var content: some View {
        if let p = game.coverPath, let img = NSImage(contentsOfFile: p) {
            Image(nsImage: img).resizable().scaledToFill()
        } else if let id = game.steamAppID {
            RemoteImage(urls: Covers.legacyHeaders(id).compactMap { $0 }, appID: id,
                        diskCache: Covers.cacheFile(appID: id)) { fallback }
        } else if game.kind == .native, let p = game.path {
            ZStack {
                LinearGradient(colors: [.gray.opacity(0.4), .gray.opacity(0.15)], startPoint: .top, endPoint: .bottom)
                Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().scaledToFit().padding(24)
            }
        } else { fallback }
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(colors: [.purple.opacity(0.7), .indigo.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(String(game.name.prefix(1)).uppercased())
                .font(.system(size: 54, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.85))
        }
    }
}

struct GameCard: View {
    @EnvironmentObject var store: GameStore
    let game: Game
    var isSelected = false
    @State private var hover = false

    /// Todos os cartões têm exatamente esta largura (e a mesma altura).
    static let width: CGFloat = 200

    private var isRunning: Bool { store.isRunning(game) }
    private var isLaunching: Bool { store.launching.contains(game.id) && !isRunning }

    private var subtitle: String {
        [game.bottle.map { String(localized: "Bottle: \($0)") }, game.playTimeText, game.lastPlayedText]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Moldura de proporção fixa: a imagem é cortada para caber, nunca "vaza" para o vizinho.
            Color.clear
                .aspectRatio(460.0/215.0, contentMode: .fit)
                .overlay {
                    ZStack {
                        CoverView(game: game)
                        if isLaunching {
                            Color.black.opacity(0.5)
                            ProgressView("Abrindo…").colorScheme(.dark)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke((hover || isSelected) ? Color.accentColor : .clear, lineWidth: 4))
                .overlay(alignment: .topLeading) { badges.padding(6) }
                .overlay(alignment: .topTrailing) {
                    if game.isFavorite || hover {
                        Button { store.toggleFavorite(game) } label: {
                            Image(systemName: game.isFavorite ? "star.fill" : "star")
                                .foregroundStyle(game.isFavorite ? .yellow : .white)
                                .padding(6).background(.black.opacity(0.55), in: Circle())
                        }.buttonStyle(.plain).padding(6)
                    }
                }

            HStack {
                Text(game.name).font(.headline).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: game.kind.symbol).foregroundStyle(.secondary)
            }
            // Sempre ocupa uma linha, mesmo vazio, para todos os cartões terem a mesma altura.
            Text(subtitle.isEmpty ? " " : subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: GameCard.width, alignment: .topLeading)
        .onHover { hover = $0 }
        .contentShape(Rectangle())
    }

    private var badges: some View {
        HStack(spacing: 4) {
            if store.isMissing(game) { badge(String(localized: "Desinstalado"), "trash.slash", .gray) }
            if isRunning { badge(String(localized: "Jogando"), "circle.fill", .green) }
            if let s = game.status { badge(s.label, s.symbol, s.color) }
        }
    }

    private func badge(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption2.bold()).foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(color.opacity(0.9), in: Capsule())
    }
}


/// Uma linha da visualização em lista (mesmas informações do cartão, em formato compacto).
struct GameRow: View {
    @EnvironmentObject var store: GameStore
    let game: Game
    var isSelected = false
    @State private var hover = false

    private var isRunning: Bool { store.isRunning(game) }
    private var isLaunching: Bool { store.launching.contains(game.id) && !isRunning }

    var body: some View {
        HStack(spacing: 12) {
            Color.clear.aspectRatio(460.0/215.0, contentMode: .fit)
                .overlay { CoverView(game: game) }
                .frame(width: 104)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 2) {
                Text(game.name).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    Image(systemName: game.kind.symbol)
                    Text(game.kind.label + (game.bottle.map { " · \($0)" } ?? ""))
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                if isLaunching { tag(String(localized: "Abrindo…"), "hourglass", .orange) }
                if store.isMissing(game) { tag(String(localized: "Desinstalado"), "trash.slash", .gray) }
                if isRunning { tag(String(localized: "Jogando"), "circle.fill", .green) }
                if let s = game.status { tag(s.label, s.symbol, s.color) }
            }
            .frame(width: 190, alignment: .trailing)

            Text(game.playTimeText ?? "—").frame(width: 90, alignment: .trailing)
            Text(game.lastPlayedText ?? "nunca").frame(width: 110, alignment: .trailing)
                .foregroundStyle(.secondary)

            Button { store.toggleFavorite(game) } label: {
                Image(systemName: game.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(game.isFavorite ? .yellow : .secondary)
            }.buttonStyle(.plain).frame(width: 24)

            Button { store.play(game) } label: { Image(systemName: "play.fill") }
                .buttonStyle(.borderedProminent).controlSize(.small)
        }
        .font(.callout)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(height: 58)
        .background(RoundedRectangle(cornerRadius: 10)
            .fill(isSelected ? Color.accentColor.opacity(0.22) : (hover ? Color.primary.opacity(0.07) : Color.primary.opacity(0.03))))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(isSelected ? Color.accentColor : .clear, lineWidth: 3))
        .onHover { hover = $0 }
        .contentShape(Rectangle())
    }

    private func tag(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption2.bold()).foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(color.opacity(0.9), in: Capsule())
    }
}
