import Foundation
import AppKit
import SwiftUI

/// Tipo de jogo: define COMO ele é aberto.
enum GameKind: String, Codable, CaseIterable, Identifiable {
    case steam      // Steam nativo do Mac
    case native     // um .app qualquer do Mac
    case crossover  // um .exe (ou jogo Steam) dentro de um bottle do CrossOver

    var id: String { rawValue }
    var label: String {
        switch self {
        case .steam: return String(localized: "Steam")
        case .native: return String(localized: "Nativo")
        case .crossover: return String(localized: "CrossOver")
        }
    }
    var symbol: String {
        switch self {
        case .steam: return "cloud.fill"
        case .native: return "apple.logo"
        case .crossover: return "wineglass.fill"
        }
    }
}

enum GameStatus: String, Codable, CaseIterable, Identifiable {
    case wantToPlay, playing, finished, dropped
    var id: String { rawValue }
    var label: String {
        switch self {
        case .wantToPlay: return String(localized: "Quero jogar")
        case .playing: return String(localized: "Jogando")
        case .finished: return String(localized: "Zerado")
        case .dropped: return String(localized: "Abandonado")
        }
    }
    var symbol: String {
        switch self {
        case .wantToPlay: return "bookmark.fill"
        case .playing: return "play.circle.fill"
        case .finished: return "checkmark.seal.fill"
        case .dropped: return "xmark.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .wantToPlay: return .blue
        case .playing: return .green
        case .finished: return .yellow
        case .dropped: return .gray
        }
    }
}

struct Game: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var kind: GameKind
    var steamAppID: String?   // Steam nativo OU Steam dentro de um bottle
    var path: String?         // .app (nativo) ou .exe (CrossOver)
    var bottle: String?       // nome do bottle (CrossOver)

    // Recursos extras (todos opcionais, para não quebrar a lista antiga)
    var isFavorite = false
    var lastPlayed: Date?
    var playSeconds: Double = 0
    var status: GameStatus?
    var notes = ""
    var collections: [String] = []
    var coverPath: String?
    var savePaths: [String] = []
    var lastBackup: Date?
    var dailySeconds: [String: Double] = [:]   // horas jogadas por dia ("2026-11-26" -> segundos)
    var showFPS = false                        // (antigo, não usado: o FPS agora é um botão geral)
    var shotsFolder: String?                   // nome da subpasta dos prints deste jogo

    init(name: String, kind: GameKind, steamAppID: String? = nil, path: String? = nil, bottle: String? = nil) {
        self.name = name; self.kind = kind; self.steamAppID = steamAppID
        self.path = path; self.bottle = bottle
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(GameKind.self, forKey: .kind)
        steamAppID = try c.decodeIfPresent(String.self, forKey: .steamAppID)
        path = try c.decodeIfPresent(String.self, forKey: .path)
        bottle = try c.decodeIfPresent(String.self, forKey: .bottle)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        lastPlayed = try c.decodeIfPresent(Date.self, forKey: .lastPlayed)
        playSeconds = try c.decodeIfPresent(Double.self, forKey: .playSeconds) ?? 0
        status = try c.decodeIfPresent(GameStatus.self, forKey: .status)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        collections = try c.decodeIfPresent([String].self, forKey: .collections) ?? []
        coverPath = try c.decodeIfPresent(String.self, forKey: .coverPath)
        savePaths = try c.decodeIfPresent([String].self, forKey: .savePaths) ?? []
        lastBackup = try c.decodeIfPresent(Date.self, forKey: .lastBackup)
        dailySeconds = try c.decodeIfPresent([String: Double].self, forKey: .dailySeconds) ?? [:]
        showFPS = try c.decodeIfPresent(Bool.self, forKey: .showFPS) ?? false
        shotsFolder = try c.decodeIfPresent(String.self, forKey: .shotsFolder)
    }

    /// Identificador "lógico" para não adicionar o mesmo jogo duas vezes.
    var key: String {
        if let id = steamAppID { return "steam:\(bottle ?? "mac"):\(id)" }
        return "path:\(path ?? name)"
    }

    var playTimeText: String? {
        let m = Int(playSeconds / 60)
        if m < 1 { return nil }
        if m < 60 { return "\(m) min" }
        return String(format: "%d h %02d min", m / 60, m % 60)
    }

    var lastPlayedText: String? {
        guard let d = lastPlayed else { return nil }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: Date())
    }
}

/// Um jogo encontrado numa biblioteca Steam (ainda não adicionado ao launcher).
struct SteamFound: Identifiable, Hashable {
    var id: String { "\(bottle ?? "mac")-\(appID)" }
    var appID: String
    var name: String
    var bottle: String?   // nil = Steam do Mac
    var installDir: String
}

enum Days {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
    static func key(_ d: Date = Date()) -> String { formatter.string(from: d) }
}

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let steamRoot = home.appendingPathComponent("Library/Application Support/Steam")
    static let bottles = home.appendingPathComponent("Library/Application Support/CrossOver/Bottles")
    static let crossOverApp = URL(fileURLWithPath: "/Applications/CrossOver.app")
    static let cxstart = crossOverApp.appendingPathComponent("Contents/SharedSupport/CrossOver/bin/cxstart")
    static let appSupport: URL = {
        let dir = home.appendingPathComponent("Library/Application Support/GameLauncher")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    static var data: URL { appSupport.appendingPathComponent("games.json") }
    static let covers: URL = {
        let dir = appSupport.appendingPathComponent("Covers")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    static let backups = home.appendingPathComponent("Documents/Game Launcher Backups")
}

@MainActor
enum Alerts {
    static func show(_ title: String, _ message: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.addButton(withTitle: String(localized: "OK"))
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
    /// Janelinha com um campo de texto. Devolve nil se cancelar ou deixar vazio.
    static func prompt(_ title: String, _ message: String, initial: String = "", button: String) -> String? {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = initial
        a.accessoryView = field
        a.addButton(withTitle: button)
        a.addButton(withTitle: String(localized: "Cancelar"))
        a.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let v = field.stringValue.trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }
    static func confirm(_ title: String, _ message: String, button: String) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.addButton(withTitle: button)
        a.addButton(withTitle: String(localized: "Cancelar"))
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }
}
