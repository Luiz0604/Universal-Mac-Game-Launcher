import SwiftUI
import AppKit

/// Todas as capturas de tela de todos os jogos, com filtro por jogo.
struct ScreenshotsView: View {
    @EnvironmentObject var store: GameStore
    @State private var items: [Shots.Item] = []
    @State private var filter = ""        // "" = todos os jogos
    @State private var loaded = false

    private var gameNames: [String] { Array(Set(items.map(\.game))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending } }
    private var shown: [Shots.Item] { filter.isEmpty ? items : items.filter { $0.game == filter } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Jogo", selection: $filter) {
                    Text("Todos os jogos (\(items.count))").tag("")
                    ForEach(gameNames, id: \.self) { n in Text("\(n) (\(items.filter { $0.game == n }.count))").tag(n) }
                }
                .frame(width: 320)
                Text("\(shown.count) capturas").foregroundStyle(.secondary)
                Spacer()
                Button { Task { await reload() } } label: { Label("Atualizar", systemImage: "arrow.clockwise") }
                Button {
                    try? FileManager.default.createDirectory(at: Shots.root, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(Shots.root)
                } label: { Label("Abrir pasta", systemImage: "folder") }
            }.padding(12)
            Divider()

            if shown.isEmpty && loaded {
                ContentUnavailableView("Nenhuma captura ainda", systemImage: "camera.viewfinder",
                    description: Text("Com um jogo aberto, aperte \\ ou = para tirar um print.\nPasta: \(Shots.root.path)"))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 230), spacing: 16)], alignment: .leading, spacing: 18) {
                        ForEach(shown) { item in card(item) }
                    }.padding(20)
                }
            }
        }
        .task { await reload() }
        .onChange(of: store.shotsVersion) { _, _ in Task { await reload() } }
    }

    private func card(_ item: Shots.Item) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear.aspectRatio(16.0/9.0, contentMode: .fit)
                .overlay { ThumbView(url: item.url) }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(item.game).font(.caption.bold()).lineLimit(1)
            Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(width: 230, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(item.url) }
        .contextMenu {
            Button("Abrir") { NSWorkspace.shared.open(item.url) }
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Copiar imagem") {
                if let img = NSImage(contentsOf: item.url) { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([img]) }
            }
            Divider()
            Button("Apagar", role: .destructive) {
                try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                items.removeAll { $0.url == item.url }
            }
        }
    }

    private func reload() async {
        items = await Task.detached { Shots.all() }.value
        if !filter.isEmpty && !items.contains(where: { $0.game == filter }) { filter = "" }
        loaded = true
    }
}
