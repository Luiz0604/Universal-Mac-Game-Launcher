import Foundation

/// Procura, na lista de processos do Mac, quais pertencem a cada jogo.
struct Matcher: Sendable {
    let id: UUID
    let needles: [String]   // textos (minúsculos) que identificam o jogo
}

enum ProcessScanner {
    /// (pid, comando) de todos os processos. Comando já em minúsculas e com "/" no lugar de "\".
    static func list() -> [(Int32, String)] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,command="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let me = getpid()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            let t = line.drop(while: { $0 == " " })
            guard let sp = t.firstIndex(of: " "), let pid = Int32(t[t.startIndex..<sp]), pid != me else { return nil }
            let cmd = t[sp...].trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "\\", with: "/")
            if cmd.contains("/game launcher.app/") { return nil }
            return (pid, cmd)
        }
    }

    static func find(_ matchers: [Matcher]) -> [UUID: [Int32]] {
        let procs = list()
        var out: [UUID: [Int32]] = [:]
        for m in matchers where !m.needles.isEmpty {
            let pids = procs.filter { proc in m.needles.contains { proc.1.contains($0) } }.map { $0.0 }
            if !pids.isEmpty { out[m.id] = pids }
        }
        return out
    }
}
