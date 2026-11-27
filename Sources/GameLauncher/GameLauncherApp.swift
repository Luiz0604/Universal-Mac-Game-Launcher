import SwiftUI

@main
struct GameLauncherApp: App {
    @StateObject private var store = GameStore.shared

    init() {
        UserDefaults.standard.register(defaults: ["screenshotKeys": true, "padScreenshot": true])
        _ = Gamepad.shared
        HotKey.install { QuickPanel.shared.toggle() }
    }

    var body: some Scene {
        Window("Game Launcher", id: "main") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 860, minHeight: 540)
        }

        MenuBarExtra("Game Launcher", systemImage: "gamecontroller.fill") {
            MenuContent().environmentObject(store)
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuContent: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.openWindow) private var openWindow
    @AppStorage("padSwapAB") private var swapAB = false
    @AppStorage("screenshotKeys") private var screenshotKeys = true
    @AppStorage("showFPS") private var showFPS = false
    @AppStorage("padScreenshot") private var padScreenshot = true

    var body: some View {
        let runningGames = store.games.filter { store.isRunning($0) }
        if !runningGames.isEmpty {
            Section("Em execução") {
                ForEach(runningGames) { g in Button("Encerrar \(g.name)") { store.stop(g) } }
            }
        }
        Section("Jogar") {
            ForEach(store.recent.prefix(8)) { g in Button(g.name) { store.play(g) } }
        }
        Divider()
        Button("Abrir biblioteca") { NSApp.activate(ignoringOtherApps: true); openWindow(id: "main") }
        Button("Busca rápida (⌃⌥ Espaço)") { QuickPanel.shared.show() }
        Button("Fechar tudo…") { store.closeAll() }
        Toggle("Controle Nintendo (trocar A/B)", isOn: $swapAB)
        Toggle("Print com \\ ou = durante o jogo", isOn: $screenshotKeys)
        Toggle("Botão central do controle (Xbox/PS) tira print durante o jogo", isOn: $padScreenshot)
        Toggle("Abrir jogos com FPS (Metal HUD)", isOn: $showFPS)
        Menu("Idioma") {
            ForEach(AppLanguage.allCases) { l in
                Button { l.choose() } label: {
                    if l == AppLanguage.current { Label(l.title, systemImage: "checkmark") } else { Text(l.title) }
                }
            }
        }
        Divider()
        Button("Sair") { NSApp.terminate(nil) }
    }
}
