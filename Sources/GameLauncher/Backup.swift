import Foundation

/// Backup simples das pastas de save: copia tudo e compacta num .zip em Documentos.
enum Backup {
    /// Pastas que provavelmente guardam saves (você confirma na tela de edição).
    static func suggestions(for g: Game) -> [String] {
        let fm = FileManager.default
        var out: [String] = []
        func add(_ u: URL) { var d: ObjCBool = false; if fm.fileExists(atPath: u.path, isDirectory: &d), d.boolValue { out.append(u.path) } }

        if let id = g.steamAppID {
            let base: URL = g.bottle.map { Paths.bottles.appendingPathComponent($0).appendingPathComponent("drive_c/Program Files (x86)/Steam") } ?? Paths.steamRoot
            let users = (try? fm.contentsOfDirectory(atPath: base.appendingPathComponent("userdata").path)) ?? []
            for u in users { add(base.appendingPathComponent("userdata/\(u)/\(id)")) }
        }
        if g.kind == .crossover, let b = g.bottle {
            let home = Paths.bottles.appendingPathComponent(b).appendingPathComponent("drive_c/users/crossover")
            for sub in ["Documents", "Saved Games", "AppData/Roaming", "AppData/Local"] { add(home.appendingPathComponent(sub)) }
        }
        if g.kind != .crossover {
            add(Paths.home.appendingPathComponent("Library/Application Support/\(g.name)"))
        }
        return out.filter { !g.savePaths.contains($0) }
    }

    static func run(_ g: Game) throws -> URL {
        let fm = FileManager.default
        guard !g.savePaths.isEmpty else { throw NSError(domain: "Backup", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "Nenhuma pasta de save definida.")]) }
        let safe = g.name.replacingOccurrences(of: "/", with: "-")
        let outDir = Paths.backups.appendingPathComponent(safe)
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

        let staging = fm.temporaryDirectory.appendingPathComponent("gl-backup-\(UUID().uuidString)/\(safe)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging.deletingLastPathComponent()) }
        for (i, p) in g.savePaths.enumerated() {
            let src = URL(fileURLWithPath: p)
            guard fm.fileExists(atPath: p) else { continue }
            try fm.copyItem(at: src, to: staging.appendingPathComponent("\(i + 1) - \(src.lastPathComponent)"))
        }

        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm"
        let zip = outDir.appendingPathComponent("\(safe) \(f.string(from: Date())).zip")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--keepParent", staging.path, zip.path]
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw NSError(domain: "Backup", code: 2, userInfo: [NSLocalizedDescriptionKey: String(localized: "Não consegui compactar os saves.")]) }
        return zip
    }
}
