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
            if !env.isEmpty { try await prepareSteamForHUD(env) }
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

    /// O Steam passa a variável para os jogos só se ELE mesmo for aberto com ela.
    private static func prepareSteamForHUD(_ env: [String: String]) async throws {
        let running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.valvesoftware.steam" }
        if running {
            await MainActor.run {
                Toast.show(String(localized: "O Steam já estava aberto: feche o Steam e abra o jogo de novo pelo launcher para o FPS aparecer."), symbol: "exclamationmark.triangle.fill", seconds: 5)
            }
        } else if let steam = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.valvesoftware.steam") {
            try await openApp(steam, activate: false, env: env)
            try await Task.sleep(for: .seconds(8))   // espera o Steam subir
        }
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
        if let id = game.steamAppID {
            let steamExe = bottleDir.appendingPathComponent("drive_c/Program Files (x86)/Steam/steam.exe")
            args += [steamExe.path, "-applaunch", id]
        } else if let exe = game.path {
            guard FileManager.default.fileExists(atPath: exe) else {
                throw LaunchError(message: String(localized: "Não encontrei o arquivo: \(exe)"))
            }
            args += ["--workdir", (exe as NSString).deletingLastPathComponent, exe]
        } else {
            throw LaunchError(message: String(localized: "Jogo sem .exe definido."))
        }

        // 1) abre o CrossOver  2) manda rodar no bottle certo  (o bottle sobe sozinho)
        try await openApp(Paths.crossOverApp, activate: false)
        let p = Process()
        p.executableURL = Paths.cxstart
        p.arguments = args
        if !env.isEmpty { p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 } }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()   // não esperamos terminar: o jogo continua rodando sozinho
    }

    private static func openApp(_ url: URL, activate: Bool = true, env: [String: String] = [:]) async throws {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = activate
        if !env.isEmpty { cfg.environment = env }
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }
}
