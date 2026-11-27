import SwiftUI
import AppKit
import Carbon
import ImageIO

// MARK: Capturas de tela
enum Shots {
    /// Pasta única dos prints: uma subpasta por jogo.
    static let root = Paths.home.appendingPathComponent("Desktop/Prints My Launcher")

    struct Item: Identifiable, Hashable {
        var id: URL { url }
        let url: URL
        let game: String
        let date: Date
    }

    static func sanitize(_ s: String) -> String {
        s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
    }

    static func dir(for g: Game) -> URL { root.appendingPathComponent(g.shotsFolder ?? sanitize(g.name)) }

    private static func pngs(in dir: URL) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "png" }
    }

    /// Prints de um jogo, do mais novo para o mais antigo.
    static func list(for g: Game) -> [URL] {
        pngs(in: dir(for: g)).sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Todos os prints de todos os jogos.
    static func all() -> [Item] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                                    options: [.skipsHiddenFiles])) ?? []
        var out: [Item] = []
        for f in folders where (try? f.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            for u in pngs(in: f) {
                let d = (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                out.append(Item(url: u, game: f.lastPathComponent, date: d))
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    static func take(for game: Game) async -> URL? {
        let folder = dir(for: game)
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = folder.appendingPathComponent("\(f.string(from: Date())).png")
        return await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-m", "-t", "png", url.path]   // -x: sem som do sistema, -m: tela principal
            guard (try? p.run()) != nil else { return nil }
            p.waitUntilExit()
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            return (p.terminationStatus == 0 && size > 0) ? url : nil
        }.value
    }
}

/// Miniaturas leves (não carrega o PNG inteiro na memória).
enum Thumbs {
    private static let cache = NSCache<NSURL, NSImage>()

    static func image(_ url: URL, maxPixels: CGFloat = 520) -> NSImage? {
        if let c = cache.object(forKey: url as NSURL) { return c }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: .zero)
        cache.setObject(img, forKey: url as NSURL)
        return img
    }
}

struct ThumbView: View {
    let url: URL
    @State private var image: NSImage?
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Color.gray.opacity(0.2) }
        }
        .task(id: url) { image = await Task.detached { Thumbs.image(url) }.value }
    }
}

// MARK: Aviso rápido no canto da tela (aparece até por cima de jogo em tela cheia)
@MainActor
enum Toast {
    private static var panel: NSPanel?

    static func show(_ text: String, symbol: String = "camera.fill", seconds: Double = 2.2) {
        panel?.orderOut(nil)
        let host = NSHostingView(rootView: ToastView(text: text, symbol: symbol))
        let size = host.fittingSize
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentView = host
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .screenSaver
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        if let f = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.maxX - size.width - 20, y: f.maxY - size.height - 20))
        }
        p.orderFrontRegardless()
        panel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if panel === p { p.orderOut(nil); panel = nil }
        }
    }
}

struct ToastView: View {
    let text: String
    let symbol: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title3)
            Text(text).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: 380, alignment: .leading)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 12))
        .padding(6)
    }
}

// MARK: Teclas globais — só existem enquanto há um jogo aberto
@MainActor
enum GameKeys {
    private static var registered = Set<UInt32>()

    /// Liga/desliga as teclas de print conforme há jogo aberto e conforme a opção do menu.
    static func sync(active: Bool) {
        let want: Set<UInt32> = (active && UserDefaults.standard.bool(forKey: "screenshotKeys")) ? [10, 11, 12] : []
        for id in registered.subtracting(want) { HotKey.unregister(id: id) }
        for id in want.subtracting(registered) {
            switch id {
            case 10: HotKey.register(id: id, keyCode: kVK_ANSI_Backslash) { GameStore.shared.takeScreenshot() }
            case 11: HotKey.register(id: id, keyCode: kVK_ISO_Section) { GameStore.shared.takeScreenshot() }   // "\" no ABNT2
            default: HotKey.register(id: id, keyCode: kVK_ANSI_Equal) { GameStore.shared.takeScreenshot() }
            }
        }
        registered = want
    }
}
