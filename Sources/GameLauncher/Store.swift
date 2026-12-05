import Foundation
import SwiftUI
import AppKit

/// Guarda a lista de jogos, salva em disco e vigia quais jogos estão abertos.
@MainActor
final class GameStore: ObservableObject {
    static let shared = GameStore()

    @Published var games: [Game] = [] { didSet { save(); rebuildMatchers() } }
    @Published var folders: [String] = [] { didSet { saveFolders() } }   // coleções (inclusive vazias)
    @Published private(set) var running: [UUID: [Int32]] = [:]
    @Published private(set) var launching: Set<UUID> = []
    @Published private(set) var missing: Set<UUID> = []   // jogos desinstalados (arquivos sumiram)
    func isMissing(_ g: Game) -> Bool { missing.contains(g.id) }

    private var matchers: [Matcher] = []
    private var installDirCache: [String: String] = [:]
    private var lastTick = Date()

    private init() {
        load()
        migrateSteamEntries()
        if let d = try? Data(contentsOf: foldersURL), let f = try? JSONDecoder().decode([String].self, from: d) { folders = f }
        rebuildMatchers()
        startMonitor()
    }

    // MARK: Persistência
    private func load() {
        guard let data = try? Data(contentsOf: Paths.data),
              let list = try? JSONDecoder().decode([Game].self, from: data) else { return }
        games = list
    }

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(games) { try? data.write(to: Paths.data) }
    }

    // MARK: Lista
    /// Jogos antigos cadastrados como "arquivo solto" mas que na verdade são do Steam passam a abrir pelo Steam.
    private func migrateSteamEntries() {
        var out: [Game] = []
        var changed = false
        for g in games {
            let p = Scanner.promoteToSteam(g)
            if p.steamAppID != g.steamAppID { changed = true }
            if let i = out.firstIndex(where: { $0.key == p.key }) {
                changed = true
                if p.playSeconds > out[i].playSeconds { out[i] = p }
                continue
            }
            out.append(p)
        }
        if changed { games = out }
    }

    func add(_ original: Game) {
        let game = Scanner.promoteToSteam(original)
        guard !games.contains(where: { $0.key == game.key }) else { return }
        games.append(game)
        games.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func remove(_ game: Game) { games.removeAll { $0.id == game.id } }

    func mutate(_ id: UUID, _ change: (inout Game) -> Void) {
        guard let i = games.firstIndex(where: { $0.id == id }) else { return }
        change(&games[i])
    }

    func toggleFavorite(_ game: Game) { mutate(game.id) { $0.isFavorite.toggle() } }

    func contains(steam found: SteamFound) -> Bool {
        games.contains { $0.steamAppID == found.appID && $0.bottle == found.bottle }
    }

    private var foldersURL: URL { Paths.appSupport.appendingPathComponent("collections.json") }
    private func saveFolders() { if let d = try? JSONEncoder().encode(folders) { try? d.write(to: foldersURL) } }

    var allCollections: [String] {
        Array(Set(folders + games.flatMap { $0.collections })).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Cria uma coleção (ou devolve a que já existe com esse nome).
    @discardableResult
    func createCollection(_ name: String) -> String? {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return nil }
        if let ex = allCollections.first(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { return ex }
        folders.append(n)
        return n
    }

    func renameCollection(_ old: String, to new: String) {
        let n = new.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != old, !allCollections.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) else { return }
        folders = (folders.filter { $0 != old } + [n])
        games = games.map { g in var c = g; c.collections = c.collections.map { $0 == old ? n : $0 }; return c }
    }

    func deleteCollection(_ name: String) {
        folders.removeAll { $0 == name }
        games = games.map { g in var c = g; c.collections.removeAll { $0 == name }; return c }
    }

    func setMembership(_ game: Game, in collection: String, _ on: Bool) {
        mutate(game.id) { g in
            g.collections.removeAll { $0 == collection }
            if on { g.collections.append(collection) }
        }
    }

    var recent: [Game] {
        games.filter { $0.lastPlayed != nil }.sorted { $0.lastPlayed! > $1.lastPlayed! }
    }

    func isRunning(_ g: Game) -> Bool { running[g.id] != nil }

    // MARK: Jogar / encerrar
    func play(_ game: Game) {
        if isMissing(game) {
            Alerts.show(String(localized: "“\(game.name)” não está instalado"), String(localized: "Os arquivos do jogo não foram encontrados (desinstalado ou disco desconectado). Reinstale ou remova da biblioteca."))
            return
        }
        if isRunning(game) {
            if game.kind == .native, let p = game.path,
               let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == p }) {
                app.activate()
            } else {
                Alerts.show(String(localized: "“\(game.name)” já está aberto"), String(localized: "Para evitar abrir duas vezes, não iniciei de novo. Use “Encerrar jogo” se quiser reiniciar."))
            }
            return
        }
        mutate(game.id) { $0.lastPlayed = Date() }
        launching.insert(game.id)
        Task {
            do { try await Launcher.launch(game) }
            catch { Alerts.show(String(localized: "Não deu para abrir"), error.localizedDescription) }
            try? await Task.sleep(for: .seconds(8))
            launching.remove(game.id)
        }
    }

    func stop(_ game: Game) {
        guard let pids = running[game.id] else { return }
        pids.forEach { kill($0, SIGTERM) }
        Task.detached {
            try? await Task.sleep(for: .seconds(4))
            pids.forEach { kill($0, SIGKILL) }   // se ainda estiver vivo, força
        }
    }

    /// Encerra todos os jogos, o bottle (wineserver) e o CrossOver.
    func closeAll() {
        guard Alerts.confirm(String(localized: "Fechar tudo?"),
                             String(localized: "Vou encerrar todos os jogos abertos, os bottles e o CrossOver. Progresso não salvo nos jogos será perdido."),
                             button: String(localized: "Fechar tudo")) else { return }
        running.values.flatMap { $0 }.forEach { kill($0, SIGTERM) }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.codeweavers.CrossOver") {
            app.terminate()
        }
        Task.detached {
            func crossOverPIDs() -> [Int32] {
                ProcessScanner.list().filter { $0.1.contains("/crossover.app/") }.map { $0.0 }
            }
            try? await Task.sleep(for: .seconds(1.5))
            crossOverPIDs().forEach { kill($0, SIGTERM) }
            try? await Task.sleep(for: .seconds(3))
            crossOverPIDs().forEach { kill($0, SIGKILL) }
        }
    }

    // MARK: Backup
    func backup(_ game: Game) {
        Task {
            do {
                let url = try await Task.detached { try Backup.run(game) }.value
                mutate(game.id) { $0.lastBackup = Date() }
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                Alerts.show(String(localized: "Falha no backup"), error.localizedDescription)
            }
        }
    }

    // MARK: Vigia de processos
    private func installDir(for g: Game) -> String? {
        guard let id = g.steamAppID else { return nil }
        if let c = installDirCache[g.key] { return c }
        let d = Scanner.installDir(appID: id, bottle: g.bottle)
        if let d { installDirCache[g.key] = d }
        return d
    }

    private func needles(for g: Game) -> [String] {
        switch g.kind {
        case .native:
            guard let p = g.path else { return [] }
            return [p.lowercased() + "/"]
        case .steam:
            guard let d = installDir(for: g) else { return [] }
            return ["/steamapps/common/\(d.lowercased())/"]
        case .crossover:
            if g.steamAppID != nil {
                guard let d = installDir(for: g) else { return [] }
                return ["/steamapps/common/\(d.lowercased())/"]
            }
            guard let p = g.path else { return [] }
            return ["/" + (p as NSString).lastPathComponent.lowercased()]
        }
    }

    private func rebuildMatchers() {
        matchers = games.map { Matcher(id: $0.id, needles: needles(for: $0)) }
    }

    private func startMonitor() {
        Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                let ms = self.matchers
                let found = await Task.detached(priority: .utility) { ProcessScanner.find(ms) }.value
                self.apply(found)
                if tick % 3 == 0 {   // confere instalação a cada ~15 s
                    let list = self.games
                    let gone = await Task.detached(priority: .utility) {
                        Set(list.filter { Scanner.isUninstalled($0) }.map(\.id))
                    }.value
                    if gone != self.missing { self.missing = gone }
                }
                tick += 1
                // Com jogo aberto (ou abrindo) confere a cada 3 s; parado, a cada 5 s — gasta menos bateria.
                let busy = !self.running.isEmpty || !self.launching.isEmpty
                try? await Task.sleep(for: .seconds(busy ? 3 : 5))
            }
        }
    }

    private func apply(_ found: [UUID: [Int32]]) {
        let now = Date()
        let dt = min(now.timeIntervalSince(lastTick), 10)
        lastTick = now
        let newlyStarted = Set(found.keys).subtracting(running.keys)
        for id in found.keys {
            mutate(id) { g in
                g.dailySeconds[Days.key(now), default: 0] += dt
                g.playSeconds += dt
                if newlyStarted.contains(id) { g.lastPlayed = now }
            }
        }
        if Set(found.keys) != Set(running.keys) || found != running { running = found }
        GameKeys.sync(active: !running.isEmpty)
    }

    // MARK: Prints e FPS (teclas globais durante o jogo)
    /// O jogo aberto mais recentemente.
    var foregroundGame: Game? {
        running.keys.compactMap { id in games.first { $0.id == id } }
            .max { ($0.lastPlayed ?? .distantPast) < ($1.lastPlayed ?? .distantPast) }
    }

    @Published var shotsVersion = 0   // sobe a cada print novo (a aba Capturas se atualiza)

    func takeScreenshot() {
        guard var g = foregroundGame else { return }
        if g.shotsFolder == nil {   // fixa a pasta do jogo (assim renomear o jogo não separa os prints)
            let folder = Shots.sanitize(g.name)
            mutate(g.id) { $0.shotsFolder = folder }
            g.shotsFolder = folder
        }
        let game = g
        Task {
            if await Shots.take(for: game) != nil {
                NSSound(named: "Tink")?.play()
                shotsVersion += 1
                Toast.show(String(localized: "Print salvo · \(game.name)"))
            } else {
                Toast.show(String(localized: "Não consegui salvar o print. Libere “Gravação de Tela” (e acesso à Mesa) para o Game Launcher em Ajustes do Sistema › Privacidade e Segurança."),
                           symbol: "exclamationmark.triangle.fill", seconds: 6)
            }
        }
    }

    // MARK: Capas automáticas
    @Published var coverStatus: String?

    func fetchMissingCovers() {
        guard coverStatus == nil else { return }
        let targets = games.filter { $0.coverPath == nil && $0.steamAppID == nil }
        guard !targets.isEmpty else {
            Alerts.show(String(localized: "Nada a fazer"), String(localized: "Todos os jogos já têm capa (os da Steam usam a capa oficial)."))
            return
        }
        Task {
            var found = 0
            var missing: [String] = []
            for (i, g) in targets.enumerated() {
                coverStatus = String(localized: "Buscando capas… \(i + 1)/\(targets.count) · \(g.name)")
                if let path = await Covers.autoCover(for: g.name) {
                    mutate(g.id) { $0.coverPath = path }
                    found += 1
                } else { missing.append(g.name) }
                try? await Task.sleep(for: .milliseconds(300))
            }
            coverStatus = nil
            var msg = missing.isEmpty ? String(localized: "Todas as capas foram encontradas.") :
                String(localized: "Não achei com segurança: \(missing.joined(separator: ", ")).\n\nPara esses, use Editar detalhes… e digite o nome do jogo na pesquisa.")
            if found == 0 && missing.isEmpty { msg = String(localized: "Nada novo.") }
            Alerts.show(String(localized: "Capas encontradas: \(found) de \(targets.count)"), msg)
        }
    }
}
