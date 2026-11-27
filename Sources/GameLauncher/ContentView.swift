import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum SideItem: Hashable {
    case all, favorites, stats, shots
    case kind(GameKind)
    case status(GameStatus)
    case collection(String)
}

enum SortOption: String, CaseIterable, Identifiable {
    case name, recent, mostPlayed, kind
    var id: String { rawValue }
    var label: String {
        switch self {
        case .name: return String(localized: "Nome")
        case .recent: return String(localized: "Último jogado")
        case .mostPlayed: return String(localized: "Mais jogado")
        case .kind: return String(localized: "Tipo")
        }
    }
}

/// Posição real de cada capa na tela (para o controle saber quantas colunas existem de verdade).
struct CardFrames: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

struct PendingExe: Identifiable { let id = UUID(); let url: URL }

struct ContentView: View {
    @EnvironmentObject var store: GameStore
    @AppStorage("sort") private var sortRaw = SortOption.name.rawValue
    @State private var side: SideItem? = .all
    @State private var search = ""
    @State private var showAdd = false
    @State private var editing: Game?
    @State private var bigPicture = false
    @State private var enteredFullScreen = false
    @State private var dropTargeted = false
    @State private var pendingExe: PendingExe?
    @State private var exeQueue: [URL] = []
    @State private var padSelected: UUID?
    @State private var columns = 4
    @AppStorage("viewMode") private var viewMode = "grid"   // "grid" ou "list"
    private var isList: Bool { viewMode == "list" }
    @ObservedObject private var pad = Gamepad.shared
    @AppStorage("padSwapAB") private var swapAB = false
    @AppStorage("showFPS") private var showFPS = false

    private var sort: SortOption { SortOption(rawValue: sortRaw) ?? .name }
    private var current: SideItem { side ?? .all }

    private func matches(_ g: Game) -> Bool {
        switch current {
        case .all: return true
        case .favorites: return g.isFavorite
        case .stats, .shots: return true
        case .kind(let k): return g.kind == k
        case .status(let s): return g.status == s
        case .collection(let c): return g.collections.contains(c)
        }
    }

    private var shown: [Game] {
        let list = store.games.filter { matches($0) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
        let sorted: [Game]
        switch sort {
        case .name: sorted = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .recent: sorted = list.sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        case .mostPlayed: sorted = list.sorted { $0.playSeconds > $1.playSeconds }
        case .kind: sorted = list.sorted { ($0.kind.rawValue, $0.name) < ($1.kind.rawValue, $1.name) }
        }
        return sorted.filter(\.isFavorite) + sorted.filter { !$0.isFavorite }   // favoritos primeiro
    }

    private var recents: [Game] { Array(store.recent.prefix(6)) }

    var body: some View {
        ZStack {
            mainView
            if bigPicture {
                BigPictureView(games: shown, onExit: exitBigPicture).transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if let s = store.coverStatus {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(s).font(.callout) }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule()).padding(.top, 8)
            }
        }
        .sheet(isPresented: $showAdd) { AddGameView().environmentObject(store) }
        .sheet(item: $editing) { EditGameView(game: $0).environmentObject(store) }
        .sheet(item: $pendingExe, onDismiss: nextExe) { DropExeSheet(url: $0.url).environmentObject(store) }
        .onAppear(perform: installPad)
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: handleDrop)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, dash: [10]))
                    .padding(6).allowsHitTesting(false)
            }
        }
    }

    // MARK: Tela principal
    private var mainView: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            detail
                .searchable(text: $search, prompt: "Buscar jogo")
                .toolbar {
                    ToolbarItemGroup {
                        Picker("Visualização", selection: $viewMode) {
                            Image(systemName: "square.grid.2x2").tag("grid").help("Ver em grade")
                            Image(systemName: "list.bullet").tag("list").help("Ver em lista")
                        }
                        .pickerStyle(.segmented)
                        Picker("Ordenar", selection: $sortRaw) {
                            ForEach(SortOption.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        Button { enterBigPicture() } label: { Label("Tela cheia", systemImage: "tv") }
                            .help("Modo tela cheia (use teclado ou controle)")
                        Toggle(isOn: $showFPS) { Label("FPS", systemImage: "speedometer") }
                            .toggleStyle(.button)
                            .help(showFPS ? String(localized: "Contador de FPS LIGADO: os jogos abrem com o Metal HUD") : String(localized: "Contador de FPS desligado. Clique para abrir os jogos com o Metal HUD"))
                        Button { store.fetchMissingCovers() } label: { Label("Buscar capas", systemImage: "photo.on.rectangle.angled") }
                            .help("Busca sozinha a capa de todo jogo sem imagem")
                            .disabled(store.coverStatus != nil)
                        Button { store.closeAll() } label: { Label("Fechar tudo", systemImage: "power") }
                            .help("Fechar jogos, bottles e CrossOver")
                        Button { showAdd = true } label: { Label("Adicionar jogo", systemImage: "plus") }
                    }
                }
                .navigationTitle(title)
        }
    }

    private var title: String {
        switch current {
        case .all: return String(localized: "Biblioteca")
        case .favorites: return String(localized: "Favoritos")
        case .stats: return String(localized: "Estatísticas")
        case .shots: return String(localized: "Capturas")
        case .kind(let k): return k.label
        case .status(let s): return s.label
        case .collection(let c): return c
        }
    }

    private var sidebar: some View {
        List(selection: $side) {
            Section("Biblioteca") {
                Label("Todos (\(store.games.count))", systemImage: "square.grid.2x2").tag(SideItem.all)
                Label("Favoritos (\(store.games.filter(\.isFavorite).count))", systemImage: "star").tag(SideItem.favorites)
                Label("Estatísticas", systemImage: "chart.bar.xaxis").tag(SideItem.stats)
                Label("Capturas", systemImage: "camera.viewfinder").tag(SideItem.shots)
            }
            Section("Plataforma") {
                ForEach(GameKind.allCases) { k in
                    Label("\(k.label) (\(store.games.filter { $0.kind == k }.count))", systemImage: k.symbol).tag(SideItem.kind(k))
                }
            }
            Section("Status") {
                ForEach(GameStatus.allCases) { s in
                    Label("\(s.label) (\(store.games.filter { $0.status == s }.count))", systemImage: s.symbol).tag(SideItem.status(s))
                }
            }
            Section {
                ForEach(store.allCollections, id: \.self) { c in
                    Label("\(c) (\(store.games.filter { $0.collections.contains(c) }.count))", systemImage: "folder")
                        .tag(SideItem.collection(c))
                        .contextMenu {
                            Button("Renomear…") { renameCollection(c) }
                            Button("Apagar coleção", role: .destructive) { deleteCollection(c) }
                        }
                        .dropDestination(for: String.self) { ids, _ in
                            for g in store.games where ids.contains(g.id.uuidString) { store.setMembership(g, in: c, true) }
                            return true
                        }
                }
            } header: {
                HStack {
                    Text("Coleções")
                    Spacer()
                    Button { newCollection() } label: { Image(systemName: "plus.circle") }
                        .buttonStyle(.plain).help("Nova coleção")
                }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if current == .shots {
            ScreenshotsView()
        } else if current == .stats {
            StatsView()
        } else if store.games.isEmpty {
            ContentUnavailableView("Nenhum jogo ainda", systemImage: "gamecontroller",
                description: Text("Clique em + (a aba Detectar acha tudo sozinha) ou arraste um .app ou .exe para cá."))
        } else {
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            if current == .all && search.isEmpty && !recents.isEmpty { recentSection }
                            grid(shown, selectable: true)
                        }.padding(20)
                        .coordinateSpace(name: "cardgrid")
                    }
                    .onPreferenceChange(CardFrames.self) { frames in
                        guard frames.count > 1 else { return }
                        let rows = Dictionary(grouping: frames.values, by: { Int($0.minY.rounded()) })
                        let c = rows.values.map(\.count).max() ?? 1
                        if c != columns { columns = c }
                    }
                    .onChange(of: padSelected) { _, id in
                        if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                    }
                }
                .onAppear { columns = columnCount(geo.size.width) }
                .onChange(of: geo.size.width) { _, w in columns = columnCount(w) }
            }
            .safeAreaInset(edge: .bottom) { if pad.connected { padHint } }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Jogados recentemente").font(.title3.bold())
                Spacer()
                if let first = recents.first {
                    Button { store.play(first) } label: { Label("Continuar: \(first.name)", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent)
                }
            }
            grid(recents, selectable: false)
            Divider().padding(.top, 6)
            Text("Todos os jogos").font(.title3.bold())
        }
    }

    @ViewBuilder private func grid(_ list: [Game], selectable: Bool) -> some View {
        if isList {
            LazyVStack(spacing: 6) {
                ForEach(list) { game in
                    GameRow(game: game, isSelected: selectable && padSelected == game.id)
                        .id(selectable ? AnyHashable(game.id) : AnyHashable("recent-\(game.id)"))
                        .onTapGesture { store.play(game) }
                        .draggable(game.id.uuidString)
                        .contextMenu { menu(for: game) }
                }
            }
        } else {
            cardGrid(list, selectable: selectable)
        }
    }

    private func cardGrid(_ list: [Game], selectable: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: GameCard.width, maximum: GameCard.width), spacing: 18)], alignment: .leading, spacing: 20) {
            ForEach(list) { game in
                GameCard(game: game, isSelected: selectable && padSelected == game.id)
                    .id(selectable ? AnyHashable(game.id) : AnyHashable("recent-\(game.id)"))
                    .background {
                        if selectable {
                            GeometryReader { g in
                                Color.clear.preference(key: CardFrames.self, value: [game.id: g.frame(in: .named("cardgrid"))])
                            }
                        }
                    }
                    .onTapGesture { store.play(game) }
                    .draggable(game.id.uuidString)
                    .contextMenu { menu(for: game) }
            }
        }
    }

    private func newCollection() {
        if let n = Alerts.prompt(String(localized: "Nova coleção"), String(localized: "Dê um nome para a pasta (ex.: Para zerar, Co-op):"), button: String(localized: "Criar")),
           let c = store.createCollection(n) { side = .collection(c) }
    }

    private func renameCollection(_ old: String) {
        guard let n = Alerts.prompt(String(localized: "Renomear coleção"), String(localized: "Novo nome:"), initial: old, button: String(localized: "Renomear")) else { return }
        store.renameCollection(old, to: n)
        if case .collection(old)? = side { side = .collection(n) }
    }

    private func deleteCollection(_ name: String) {
        guard Alerts.confirm(String(localized: "Apagar a coleção “\(name)”?"), String(localized: "Os jogos continuam na biblioteca; só a pasta é removida."), button: String(localized: "Apagar")) else { return }
        store.deleteCollection(name)
        if case .collection(name)? = side { side = .all }
    }

    private func columnCount(_ width: CGFloat) -> Int { max(1, Int((width - 40 + 18) / (GameCard.width + 18))) }

    private var padHint: some View {
        HStack(spacing: 16) {
            Image(systemName: "gamecontroller.fill")
            Text(String(localized: "\(pad.labels.confirm) jogar · \(pad.labels.x) favoritar · \(pad.labels.y) editar · \(pad.labels.lb)/\(pad.labels.rb) categoria · \(pad.labels.menu) tela cheia"))
            Spacer()
            Toggle("Controle Nintendo (trocar A/B)", isOn: $swapAB).toggleStyle(.checkbox)
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: Controle (Xbox / Switch)
    private func installPad() {
        Gamepad.shared.push("library", PadHandler(
            move: { padMove($0) },
            select: { if let g = padGame { store.play(g) } },
            back: { padSelected = nil },
            x: { if let g = padGame { store.toggleFavorite(g) } },
            y: { if let g = padGame { editing = g } },
            start: { if bigPicture { exitBigPicture() } else { enterBigPicture() } },
            shoulder: { padCycleSidebar($0) }))
    }

    private var padGame: Game? { shown.first { $0.id == padSelected } }

    private func padMove(_ d: PadDir) {
        let list = shown
        guard !list.isEmpty else { return }
        guard let id = padSelected, let i = list.firstIndex(where: { $0.id == id }) else {
            padSelected = list[0].id; return
        }
        let cols = isList ? 1 : columns   // na lista, cima/baixo andam de 1 em 1
        let n: Int
        switch d {
        case .left: n = i - 1
        case .right: n = i + 1
        case .up: n = i - cols
        case .down: n = i + cols
        }
        if list.indices.contains(n) { padSelected = list[n].id }
        else if d == .down, i / cols < (list.count - 1) / cols { padSelected = list.last?.id }
    }

    private func padCycleSidebar(_ delta: Int) {
        let items: [SideItem] = [.all, .favorites] + GameKind.allCases.map { SideItem.kind($0) }
        let i = items.firstIndex(of: current) ?? 0
        side = items[(i + delta + items.count) % items.count]
        padSelected = nil
    }

    @ViewBuilder private func menu(for game: Game) -> some View {
        Button("Jogar") { store.play(game) }
        if store.isRunning(game) { Button("Encerrar jogo") { store.stop(game) } }
        Button(game.isFavorite ? "Tirar dos favoritos" : "Favoritar") { store.toggleFavorite(game) }
        Button("Editar detalhes…") { editing = game }
        Menu("Coleções") {
            ForEach(store.allCollections, id: \.self) { c in
                let inside = game.collections.contains(c)
                Button { store.setMembership(game, in: c, !inside) } label: {
                    if inside { Label(c, systemImage: "checkmark") } else { Text(c) }
                }
            }
            if !store.allCollections.isEmpty { Divider() }
            Button("Nova coleção…") {
                if let n = Alerts.prompt(String(localized: "Nova coleção"), String(localized: "Dê um nome para a pasta:"), button: String(localized: "Criar")).flatMap({ store.createCollection($0) }) {
                    store.setMembership(game, in: n, true)
                }
            }
        }
        if !game.savePaths.isEmpty { Button("Fazer backup dos saves") { store.backup(game) } }
        if let p = game.path {
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
        }
        Divider()
        Button("Remover da biblioteca", role: .destructive) { store.remove(game) }
    }

    // MARK: Tela cheia
    private func enterBigPicture() {
        if let w = NSApp.keyWindow, !w.styleMask.contains(.fullScreen) {
            w.toggleFullScreen(nil); enteredFullScreen = true
        }
        withAnimation { bigPicture = true }
    }

    private func exitBigPicture() {
        withAnimation { bigPicture = false }
        if enteredFullScreen, let w = NSApp.keyWindow, w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
        enteredFullScreen = false
    }

    // MARK: Arrastar e soltar
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for p in providers {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in dropped(url) }
            }
        }
        return true
    }

    private func dropped(_ url: URL) {
        switch url.pathExtension.lowercased() {
        case "app":
            store.add(Game(name: url.deletingPathExtension().lastPathComponent, kind: .native, path: url.path))
        case "exe", "bat", "lnk":
            if let b = Scanner.bottle(forPath: url.path), Scanner.bottleNames().contains(b) {
                store.add(Game(name: url.deletingPathExtension().lastPathComponent, kind: .crossover, path: url.path, bottle: b))
            } else if pendingExe == nil { pendingExe = PendingExe(url: url) }
            else { exeQueue.append(url) }
        default: break
        }
    }

    private func nextExe() {
        if !exeQueue.isEmpty { pendingExe = PendingExe(url: exeQueue.removeFirst()) }
    }
}

/// Pergunta em qual bottle rodar um .exe solto fora dos bottles.
struct DropExeSheet: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var name: String
    @State private var bottle = ""
    private let bottles = Scanner.bottleNames()

    init(url: URL) {
        self.url = url
        _name = State(initialValue: url.deletingPathExtension().lastPathComponent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Adicionar jogo do CrossOver").font(.headline)
            Text(url.lastPathComponent).foregroundStyle(.secondary)
            TextField("Nome do jogo", text: $name)
            Picker("Bottle", selection: $bottle) { ForEach(bottles, id: \.self) { Text($0).tag($0) } }
            HStack {
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Adicionar") {
                    store.add(Game(name: name, kind: .crossover, path: url.path, bottle: bottle)); dismiss()
                }.keyboardShortcut(.defaultAction).disabled(bottle.isEmpty || name.isEmpty)
            }
        }
        .padding(20).frame(width: 380)
        .onAppear { bottle = bottles.first ?? "" }
    }
}
