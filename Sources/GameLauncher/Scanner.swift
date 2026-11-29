import Foundation

/// Procura jogos instalados (Steam do Mac, Steam dentro dos bottles, apps de jogos).
enum Scanner {
    static func libraryDirs(bottle: String?) -> [URL] {
        if let b = bottle {
            return [Paths.bottles.appendingPathComponent(b)
                .appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps")]
        }
        var libs = [Paths.steamRoot.appendingPathComponent("steamapps")]
        let vdf = libs[0].appendingPathComponent("libraryfolders.vdf")
        if let text = try? String(contentsOf: vdf, encoding: .utf8) {
            for p in matches(#""path"\s+"([^"]+)""#, in: text) {
                let url = URL(fileURLWithPath: p).appendingPathComponent("steamapps")
                if !libs.contains(url) { libs.append(url) }
            }
        }
        return libs
    }

    static func steamMac() -> [SteamFound] {
        libraryDirs(bottle: nil).flatMap { readManifests(in: $0, bottle: nil) }
    }

    static func steamBottles() -> [SteamFound] {
        bottleNames().flatMap { b in
            libraryDirs(bottle: b).flatMap { readManifests(in: $0, bottle: b) }
        }
    }

    static func installDir(appID: String, bottle: String?) -> String? {
        for dir in libraryDirs(bottle: bottle) {
            let f = dir.appendingPathComponent("appmanifest_\(appID).acf")
            if let text = try? String(contentsOf: f, encoding: .utf8),
               let d = matches(#""installdir"\s+"([^"]+)""#, in: text).first { return d }
        }
        return nil
    }

    /// Onde o jogo está no disco (para "Mostrar no Finder"): pasta do jogo na Steam,
    /// o arquivo (.app/.exe) ou, em último caso, a pasta do bottle.
    static func finderURL(for g: Game) -> URL? {
        let fm = FileManager.default
        if let id = g.steamAppID, let d = installDir(appID: id, bottle: g.bottle) {
            for lib in libraryDirs(bottle: g.bottle) {
                let u = lib.appendingPathComponent("common").appendingPathComponent(d)
                if fm.fileExists(atPath: u.path) { return u }
            }
        }
        if let p = g.path, fm.fileExists(atPath: p) { return URL(fileURLWithPath: p) }
        if let b = g.bottle {
            let u = Paths.bottles.appendingPathComponent(b)
            if fm.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    private static func hasSteamFolder(_ g: Game) -> Bool {
        guard let id = g.steamAppID, let d = installDir(appID: id, bottle: g.bottle) else { return false }
        return libraryDirs(bottle: g.bottle).contains {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("common").appendingPathComponent(d).path)
        }
    }

    /// true quando temos certeza de que o jogo não está mais no disco.
    static func isUninstalled(_ g: Game) -> Bool {
        let fm = FileManager.default
        if let b = g.bottle, !fm.fileExists(atPath: Paths.bottles.appendingPathComponent(b).path) { return true }
        if g.steamAppID != nil {
            return !hasSteamFolder(g) && !(g.path.map { fm.fileExists(atPath: $0) } ?? false)
        }
        if let p = g.path { return !fm.fileExists(atPath: p) }
        return false
    }

    static func bottleNames() -> [String] {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: Paths.bottles.path)) ?? []
        return items.filter { !$0.hasPrefix(".") }.sorted()
    }

    /// Se o caminho está dentro de um bottle, devolve o nome dele.
    static func bottle(forPath path: String) -> String? {
        let prefix = Paths.bottles.path + "/"
        guard path.hasPrefix(prefix) else { return nil }
        return String(path.dropFirst(prefix.count)).split(separator: "/").first.map(String.init)
    }

    /// Se o arquivo do jogo está dentro de uma biblioteca Steam (.../steamapps/common/<pasta>/...),
    /// o jogo deve abrir PELO Steam (senão ele perde DLCs, conta e saves). Devolve o jogo já ajustado.
    static func promoteToSteam(_ g: Game) -> Game {
        guard g.steamAppID == nil, let p = g.path, let r = p.range(of: "/steamapps/common/") else { return g }
        guard let dir = p[r.upperBound...].split(separator: "/").first.map(String.init), !dir.isEmpty else { return g }
        let b = bottle(forPath: p)   // nil = Steam do Mac
        let found = libraryDirs(bottle: b).flatMap { readManifests(in: $0, bottle: b) }
            .first { $0.installDir.caseInsensitiveCompare(dir) == .orderedSame }
        guard let f = found else { return g }
        var n = g
        n.steamAppID = f.appID
        n.bottle = b
        n.kind = (b == nil) ? .steam : .crossover
        return n
    }

    /// Apps do Mac cuja categoria é "Jogos".
    static func gameApps() -> [Game] {
        let fm = FileManager.default
        let roots = [URL(fileURLWithPath: "/Applications"), Paths.home.appendingPathComponent("Applications")]
        var out: [Game] = []
        for root in roots {
            guard let en = fm.enumerator(at: root, includingPropertiesForKeys: nil,
                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in en {
                if en.level > 2 { en.skipDescendants(); continue }
                guard url.pathExtension == "app" else { continue }
                let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
                let cat = (info?["LSApplicationCategoryType"] as? String) ?? ""
                guard cat.lowercased().contains("games") else { continue }
                let name = (info?["CFBundleDisplayName"] as? String) ?? url.deletingPathExtension().lastPathComponent
                out.append(Game(name: name, kind: .native, path: url.path))
            }
        }
        return out
    }

    private static let ignored = ["Steamworks", "Proton", "Steam Linux Runtime"]

    private static func readManifests(in dir: URL, bottle: String?) -> [SteamFound] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return files.filter { $0.hasPrefix("appmanifest_") && $0.hasSuffix(".acf") }.compactMap { f in
            guard let text = try? String(contentsOf: dir.appendingPathComponent(f), encoding: .utf8),
                  let id = matches(#""appid"\s+"(\d+)""#, in: text).first,
                  let name = matches(#""name"\s+"([^"]+)""#, in: text).first,
                  !ignored.contains(where: { name.hasPrefix($0) }) else { return nil }
            let inst = matches(#""installdir"\s+"([^"]+)""#, in: text).first ?? name
            return SteamFound(appID: id, name: name, bottle: bottle, installDir: inst)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
        }
    }
}
