import SwiftUI
import AppKit

/// Baixa imagens tentando vários endereços até um funcionar (a Steam mudou onde guarda as capas).
actor ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSString, NSData>()

    /// Tenta cada URL; se todas falharem e houver appID, pergunta à Steam o endereço certo.
    func fetch(_ urls: [URL], appID: String? = nil) async -> Data? {
        for u in urls { if let d = await get(u) { return d } }
        if let id = appID, let u = await Covers.headerFromAppDetails(id), let d = await get(u) { return d }
        return nil
    }

    private func get(_ url: URL) async -> Data? {
        if let c = cache.object(forKey: url.absoluteString as NSString) { return c as Data }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              NSImage(data: data) != nil else { return nil }
        cache.setObject(data as NSData, forKey: url.absoluteString as NSString)
        return data
    }
}

enum Covers {
    struct Online: Identifiable, Hashable {
        let id: Int
        let name: String
        let tiny: URL?

        /// Imagem grande: troca o nome do arquivo da miniatura por "header" (mantém o código do meio).
        private var derivedHeader: URL? {
            guard let t = tiny?.absoluteString, t.contains("capsule_231x87") else { return nil }
            return URL(string: t.replacingOccurrences(of: "capsule_231x87", with: "header"))
        }
        var fullURLs: [URL] { ([derivedHeader] + Covers.legacyHeaders(String(id)) + [tiny]).compactMap { $0 } }
        var thumbURLs: [URL] { ([tiny, derivedHeader] + Covers.legacyHeaders(String(id))).compactMap { $0 } }
    }

    static func legacyHeaders(_ appID: String) -> [URL?] {
        [URL(string: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(appID)/header.jpg"),
         URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/header.jpg")]
    }

    static func headerFromAppDetails(_ appID: String) async -> URL? {
        guard let url = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(appID)&filters=basic"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = json[appID] as? [String: Any],
              let d = entry["data"] as? [String: Any],
              let s = d["header_image"] as? String else { return nil }
        return URL(string: s)
    }

    static func save(imageAt url: URL) -> String? {
        let dest = Paths.covers.appendingPathComponent("\(UUID().uuidString).\(url.pathExtension.isEmpty ? "jpg" : url.pathExtension)")
        do { try FileManager.default.copyItem(at: url, to: dest); return dest.path } catch { return nil }
    }

    static func save(data: Data) -> String? {
        let dest = Paths.covers.appendingPathComponent("\(UUID().uuidString).jpg")
        do { try data.write(to: dest); return dest.path } catch { return nil }
    }

    /// Pesquisa na loja da Steam. Só devolve jogos (sem trilhas sonoras, DLCs etc.).
    static func search(_ term: String) async throws -> [Online] {
        var c = URLComponents(string: "https://store.steampowered.com/api/storesearch/")!
        c.queryItems = [.init(name: "term", value: term.trimmingCharacters(in: .whitespaces)),
                        .init(name: "l", value: "english"), .init(name: "cc", value: "us")]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { i -> Online? in
            guard let id = i["id"] as? Int, let name = i["name"] as? String else { return nil }
            if let t = i["type"] as? String, t != "app" { return nil }
            return Online(id: id, name: name, tiny: (i["tiny_image"] as? String).flatMap(URL.init(string:)))
        }.prefix(15).map { $0 }
    }

    // MARK: Busca automática (sem você escolher)
    private static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// "DarkSouls_x64 (Shipping)" -> "Dark Souls"
    static func cleanName(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: #"\(.*?\)|\[.*?\]"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        s = s.replacingOccurrences(of: #"([a-z])([A-Z])"#, with: "$1 $2", options: .regularExpression)
        let junk: Set<String> = ["x64", "x86", "win64", "win32", "shipping", "launcher", "dx11", "dx12", "exe", "64", "32"]
        return s.split(separator: " ").filter { !junk.contains($0.lowercased()) }.joined(separator: " ")
    }

    /// Procura pelo nome e só aceita se o resultado for claramente o mesmo jogo.
    static func autoCover(for name: String) async -> String? {
        let tries = [cleanName(name), name].filter { !$0.isEmpty }
        for term in tries {
            guard let results = try? await search(term) else { continue }
            let want = normalize(term)
            guard want.count >= 3 else { continue }
            let hit = results.first { normalize($0.name) == want }
                ?? results.first { let n = normalize($0.name); return want.count >= 4 && (n.hasPrefix(want) || want.hasPrefix(n)) }
            if let hit, let path = await download(hit) { return path }
        }
        return nil
    }

    static func download(_ o: Online) async -> String? {
        guard let data = await ImageLoader.shared.fetch(o.fullURLs, appID: String(o.id)) else { return nil }
        return save(data: data)
    }

    /// Cache em disco das capas dos jogos Steam da biblioteca.
    static func cacheFile(appID: String) -> URL {
        let dir = Paths.appSupport.appendingPathComponent("SteamCovers")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(appID).jpg")
    }
}

/// Mostra uma imagem da internet (tentando vários endereços) com um quadrado cinza enquanto carrega.
struct RemoteImage<P: View>: View {
    let urls: [URL]
    var appID: String? = nil
    var diskCache: URL? = nil
    @ViewBuilder var placeholder: () -> P
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { placeholder() }
        }
        .task(id: urls) {
            if let f = diskCache, let img = NSImage(contentsOf: f) { image = img; return }
            guard let data = await ImageLoader.shared.fetch(urls, appID: appID), let img = NSImage(data: data) else { return }
            if let f = diskCache { try? data.write(to: f) }
            image = img
        }
    }
}
