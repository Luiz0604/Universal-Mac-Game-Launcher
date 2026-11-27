import SwiftUI
import AppKit
import Carbon

/// Atalhos globais (funcionam sem permissão especial). Cada um tem um número de identificação.
enum HotKey {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var refs: [UInt32: EventHotKeyRef] = [:]
    private static var handlerInstalled = false

    static func register(id: UInt32, keyCode: Int, modifiers: Int = 0, action: @escaping () -> Void) {
        installHandler()
        unregister(id: id)
        var ref: EventHotKeyRef?
        let hid = EventHotKeyID(signature: OSType(0x474C4348), id: id)
        if RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hid, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
            refs[id] = ref
            actions[id] = action
        }
    }

    static func unregister(id: UInt32) {
        if let r = refs[id] { UnregisterEventHotKey(r) }
        refs[id] = nil
        actions[id] = nil
    }

    /// Busca rápida: Ctrl + Option + Espaço
    static func install(_ action: @escaping () -> Void) {
        register(id: 1, keyCode: kVK_Space, modifiers: controlKey | optionKey, action: action)
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKey.actions[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class QuickPanel: NSObject, NSWindowDelegate {
    static let shared = QuickPanel()
    private var panel: KeyPanel?

    func toggle() { panel != nil ? close() : show() }

    func show() {
        close()
        let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 460),
                         styleMask: [.borderless], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.delegate = self
        p.contentView = NSHostingView(rootView: QuickSearchView(onClose: { [weak self] in self?.close() })
            .environmentObject(GameStore.shared))
        if let f = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - 310, y: f.maxY - 140 - 460))
        }
        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    func windowDidResignKey(_ notification: Notification) { close() }
}

struct QuickSearchView: View {
    @EnvironmentObject var store: GameStore
    let onClose: () -> Void
    @State private var query = ""
    @State private var sel = 0
    @FocusState private var focus: Bool

    private var results: [Game] {
        let base = store.games.sorted {
            ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast)
        }
        let list = query.isEmpty ? base : base.filter { $0.name.localizedCaseInsensitiveContains(query) }
        return Array(list.prefix(8))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary)
                TextField("Buscar jogo…", text: $query)
                    .textFieldStyle(.plain).font(.title2)
                    .focused($focus)
                    .onSubmit(launchSelected)
            }.padding(16)

            if !results.isEmpty {
                Divider()
                ForEach(Array(results.enumerated()), id: \.element.id) { i, g in
                    HStack(spacing: 12) {
                        CoverView(game: g).frame(width: 64, height: 30).clipShape(RoundedRectangle(cornerRadius: 4))
                        Text(g.name).font(.title3)
                        Spacer()
                        if store.isRunning(g) { Text("aberto").font(.caption).foregroundStyle(.green) }
                        Image(systemName: g.kind.symbol).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .background(i == sel ? Color.accentColor.opacity(0.3) : .clear)
                    .contentShape(Rectangle())
                    .onTapGesture { sel = i; launchSelected() }
                }
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .frame(width: 620, height: 460, alignment: .top)
        .onKeyPress(.downArrow) { sel = min(sel + 1, max(results.count - 1, 0)); return .handled }
        .onKeyPress(.upArrow) { sel = max(sel - 1, 0); return .handled }
        .onKeyPress(.escape) { onClose(); return .handled }
        .onChange(of: query) { _, _ in sel = 0 }
        .onAppear { focus = true }
    }

    private func launchSelected() {
        guard results.indices.contains(sel) else { return }
        let g = results[sel]
        onClose()
        store.play(g)
    }
}
