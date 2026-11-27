import SwiftUI
import AppKit

/// Idioma do app: automático (segue o sistema) ou escolhido à mão. A troca vale depois de reabrir o app.
enum AppLanguage: String, CaseIterable, Identifiable {
    case auto, en, es, pt = "pt-BR", zh = "zh-Hans"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return String(localized: "Automático (sistema)")
        case .en: return "English"
        case .es: return "Español"
        case .pt: return "Português (Brasil)"
        case .zh: return "简体中文"
        }
    }

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "auto") ?? .auto
    }

    @MainActor
    func choose() {
        guard self != AppLanguage.current else { return }
        UserDefaults.standard.set(rawValue, forKey: "appLanguage")
        if self == .auto { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        else { UserDefaults.standard.set([rawValue], forKey: "AppleLanguages") }
        UserDefaults.standard.synchronize()

        // A troca só vale ao reabrir: oferece reiniciar agora.
        if Alerts.confirm(String(localized: "Reiniciar para trocar o idioma?"),
                          String(localized: "O app vai fechar e abrir de novo. Jogos abertos não são afetados."),
                          button: String(localized: "Reiniciar")) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "sleep 1; /usr/bin/open -n \"$0\"", Bundle.main.bundleURL.path]
            try? p.run()
            NSApp.terminate(nil)
        }
    }
}
