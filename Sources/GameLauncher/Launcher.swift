import Foundation
import AppKit

struct LaunchError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Aqui está a "mágica": para cada tipo de jogo, a sequência de passos para abri-lo.
enum Launcher {
    static func launch(_ original: Game) async throws {
        let game = Scanner.promoteToSteam(original)   // arquivo dentro do Steam => abre pelo Steam
        // Contador de FPS da Apple (Metal HUD): só liga se a variável existir quando o jogo abre.
        let env: [String: String] = UserDefaults.standard.bool(forKey: "showFPS") ? ["MTL_HUD_ENABLED": "1"] : [:]

        switch game.kind {
        case .steam:
            guard let id = game.steamAppID, let url = URL(string: "steam://rungameid/\(id)") else {
                throw LaunchError(message: String(localized: "Jogo Steam sem ID."))
            }
            try await ensureMacSteam(env)   // 1) Steam aberto e pronto  2) só então o jogo
            NSWorkspace.shared.open(url)

        case .native:
            guard let path = game.path, FileManager.default.fileExists(atPath: path) else {
                throw LaunchError(message: String(localized: "Não encontrei o app em: \(game.path ?? "?")"))
            }
            try await openApp(URL(fileURLWithPath: path), env: env)

        case .crossover:
            try await launchCrossOver(game, env: env)
        }
    }

    // MARK: Esperas ("só depois que abrir...")
    private static func sleep(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    /// Repete `check` até dar certo ou acabar o tempo. Devolve se deu certo.
    private static func waitUntil(timeout: Double, _ check: @escaping @Sendable () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if await Task.detached(operation: check).value { return true }
            await sleep(1)
        }
        return false
    }

    /// Steam do Mac: abre (se preciso), espera ele carregar e só então devolve.
    private static func ensureMacSteam(_ env: [String: String]) async throws {
        let isOpen = { NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.valvesoftware.steam" } }
        if isOpen() {
            if !env.isEmpty {
                await MainActor.run {
                    Toast.show(String(localized: "O Steam já estava aberto: feche o Steam e abra o jogo de novo pelo launcher para o FPS aparecer."), symbol: "exclamationmark.triangle.fill", seconds: 5)
                }
            }
            return
        }
        guard let steam = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.valvesoftware.steam") else { return }
        try await openApp(steam, activate: false, env: env)
        _ = await waitUntil(timeout: 60) { ProcessScanner.list().contains { $0.1.contains("steamwebhelper") } }
        await sleep(6)   // folga para o login terminar
    }

    /// A Steam (Windows) deste bottle já está rodando? (os processos do Wine não dizem o bottle: olhamos os arquivos abertos)
    private static func bottleSteamRunning(_ bottle: String) -> Bool {
        let pids = ProcessScanner.list().filter { $0.1.contains("steam/steam.exe") }.map(\.0)
        for pid in pids {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            p.arguments = ["-p", String(pid), "-Fn"]
            let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { continue }
            let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            if out.contains("/Bottles/\(bottle)/") { return true }
        }
        return false
    }

    private static func bottleSteamReady(_ bottle: String) -> Bool {
        bottleSteamRunning(bottle)
            && ProcessScanner.list().contains { $0.1.contains("steamwebhelper.exe") }
    }

    private static func launchCrossOver(_ game: Game, env: [String: String]) async throws {
        guard FileManager.default.fileExists(atPath: Paths.cxstart.path) else {
            throw LaunchError(message: String(localized: "CrossOver não encontrado em /Applications."))
        }
        guard let bottle = game.bottle else { throw LaunchError(message: String(localized: "Jogo sem bottle definido.")) }
        let bottleDir = Paths.bottles.appendingPathComponent(bottle)
        guard FileManager.default.fileExists(atPath: bottleDir.path) else {
            throw LaunchError(message: String(localized: "O bottle “\(bottle)” não existe mais."))
        }

        // Monta o comando: Steam dentro do bottle OU um .exe direto.
        var args = ["--bottle", bottle]
        if let exe = game.path, !exe.isEmpty {
            guard FileManager.default.fileExists(atPath: exe) else {
                throw LaunchError(message: String(localized: "Não encontrei o arquivo: \(exe)"))
            }
            args += ["--workdir", (exe as NSString).deletingLastPathComponent, exe]
        } else if let id = game.steamAppID {
            let steamExe = bottleDir.appendingPathComponent("drive_c/Program Files (x86)/Steam/steam.exe")
            args += [steamExe.path, "-applaunch", id]
        } else {
            throw LaunchError(message: String(localized: "Jogo sem .exe definido."))
        }

        // 1) abre o CrossOver e espera ele subir
        try await openApp(Paths.crossOverApp, activate: false)
        _ = await waitUntil(timeout: 60) {
            NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier?.hasPrefix("com.codeweavers.CrossOver") == true }
        }
        await sleep(2)

        // 2) abre a Steam deste bottle (se existir) e espera ela ficar pronta
        let steamExe = bottleDir.appendingPathComponent("drive_c/Program Files (x86)/Steam/steam.exe")
        if FileManager.default.fileExists(atPath: steamExe.path) {
            let alreadyUp = await Task.detached { bottleSteamRunning(bottle) }.value
            if !alreadyUp {
                try run(Paths.cxstart, ["--bottle", bottle, steamExe.path, "-silent"], env: env)
                _ = await waitUntil(timeout: 120) { bottleSteamReady(bottle) }
                await sleep(6)   // folga para o login terminar
            }
        }

        // 3) só agora abre o jogo
        try run(Paths.cxstart, args, env: env)
    }

    /// Roda um comando e não espera terminar (o jogo continua rodando sozinho).
    private static func run(_ exe: URL, _ args: [String], env: [String: String]) throws {
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        if !env.isEmpty { p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 } }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
    }

    private static func openApp(_ url: URL, activate: Bool = true, env: [String: String] = [:]) async throws {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = activate
        if !env.isEmpty { cfg.environment = env }
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }
}
