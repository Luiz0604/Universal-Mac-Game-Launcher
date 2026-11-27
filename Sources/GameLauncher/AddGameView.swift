import SwiftUI
import AppKit

enum AddMode: String, CaseIterable, Identifiable {
    case detect, steam, native, crossover
    var id: String { rawValue }
    var label: String {
        switch self {
        case .detect: return String(localized: "Detectar")
        case .steam: return String(localized: "Steam")
        case .native: return String(localized: "Nativo")
        case .crossover: return String(localized: "CrossOver")
        }
    }
}

struct AddGameView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss

    @State private var mode: AddMode = .detect
    @State private var steamMac: [SteamFound] = []
    @State private var steamBottles: [SteamFound] = []
    @State private var detected: [Game] = []
    @State private var scanning = true
    @State private var picked = Set<String>()

    // CrossOver manual
    @State private var exePath = ""
    @State private var exeName = ""
    @State private var bottle = ""
    private let bottles = Scanner.bottleNames()

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                ForEach(AddMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().padding()

            Group {
                switch mode {
                case .detect: detectView
                case .steam: steamList(steamMac, empty: "Nenhum jogo do Steam do Mac encontrado.")
                case .native: nativeView
                case .crossover: crossOverView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            HStack {
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if mode != .native {
                    Button("Adicionar selecionados") { addPicked() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(picked.isEmpty && !(mode == .crossover && canAddExe))
                }
            }.padding()
        }
        .frame(width: 580, height: 540)
        .onAppear {
            steamMac = Scanner.steamMac()
            steamBottles = Scanner.steamBottles()
            bottle = bottles.first ?? ""
            Task {
                detected = await Task.detached { Self.detectAll() }.value
                scanning = false
            }
        }
        .onChange(of: mode) { _, _ in picked.removeAll() }
    }

    nonisolated private static func detectAll() -> [Game] {
        let a = Scanner.steamMac().map { Game(name: $0.name, kind: .steam, steamAppID: $0.appID) }
        let b = Scanner.steamBottles().map { Game(name: $0.name, kind: .crossover, steamAppID: $0.appID, bottle: $0.bottle) }
        return a + b + Scanner.gameApps()
    }

    // MARK: Detectar tudo
    private var newDetected: [Game] { detected.filter { d in !store.games.contains { $0.key == d.key } } }

    private var detectView: some View {
        VStack {
            if scanning { ProgressView("Procurando jogos…").frame(maxHeight: .infinity) }
            else if newDetected.isEmpty {
                Text("Nenhum jogo novo encontrado. Tudo que achei já está na biblioteca.")
                    .foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                HStack {
                    Text("\(newDetected.count) jogos novos").foregroundStyle(.secondary)
                    Spacer()
                    Button(picked.count == newDetected.count ? "Limpar seleção" : "Selecionar todos") {
                        picked = picked.count == newDetected.count ? [] : Set(newDetected.map(\.key))
                    }
                }.padding(.horizontal)
                List(newDetected, id: \.key) { g in
                    Toggle(isOn: Binding(get: { picked.contains(g.key) },
                                         set: { if $0 { picked.insert(g.key) } else { picked.remove(g.key) } })) {
                        HStack {
                            Image(systemName: g.kind.symbol).frame(width: 18).foregroundStyle(.secondary)
                            Text(g.name)
                            if let b = g.bottle { Text("· \(b)").foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
    }

    // MARK: Steam (lista com checkbox)
    private func steamList(_ items: [SteamFound], empty: String) -> some View {
        Group {
            if items.isEmpty { Text(empty).foregroundStyle(.secondary) }
            else {
                List(items) { f in
                    let added = store.contains(steam: f)
                    Toggle(isOn: Binding(get: { picked.contains(f.id) || added },
                                         set: { if $0 { picked.insert(f.id) } else { picked.remove(f.id) } })) {
                        HStack {
                            Text(f.name)
                            if let b = f.bottle { Text("· \(b)").foregroundStyle(.secondary) }
                            if added { Text("já adicionado").font(.caption).foregroundStyle(.secondary) }
                        }
                    }.disabled(added)
                }
            }
        }
    }

    // MARK: Nativo
    private var nativeView: some View {
        VStack(spacing: 12) {
            Image(systemName: "apple.logo").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Escolha um aplicativo (.app) do Mac").foregroundStyle(.secondary)
            Button("Escolher app…") { chooseApp() }.controlSize(.large)
        }
    }

    // MARK: CrossOver
    private var canAddExe: Bool { !exePath.isEmpty && !bottle.isEmpty && !exeName.isEmpty }

    private var crossOverView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Jogos Steam dentro dos bottles").font(.headline).padding(.horizontal)
            steamList(steamBottles, empty: "Nenhum jogo Steam encontrado nos bottles.")
                .frame(minHeight: 150)
            Divider()
            Text("Ou escolha um .exe").font(.headline).padding(.horizontal)
            Form {
                HStack {
                    Text(exePath.isEmpty ? "Nenhum arquivo escolhido" : (exePath as NSString).lastPathComponent)
                        .lineLimit(1).foregroundStyle(.secondary)
                    Spacer()
                    Button("Escolher .exe…") { chooseExe() }
                }
                TextField("Nome do jogo", text: $exeName)
                Picker("Bottle", selection: $bottle) { ForEach(bottles, id: \.self) { Text($0).tag($0) } }
            }.formStyle(.grouped).scrollDisabled(true)
        }
    }

    // MARK: Ações
    private func addPicked() {
        if mode == .detect {
            for g in detected where picked.contains(g.key) { store.add(g) }
        } else {
            for f in steamMac + steamBottles where picked.contains(f.id) {
                store.add(Game(name: f.name, kind: f.bottle == nil ? .steam : .crossover, steamAppID: f.appID, bottle: f.bottle))
            }
        }
        if mode == .crossover && canAddExe {
            store.add(Game(name: exeName, kind: .crossover, path: exePath, bottle: bottle))
        }
        dismiss()
    }

    private func chooseApp() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.applicationBundle]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        if p.runModal() == .OK, let url = p.url {
            store.add(Game(name: url.deletingPathExtension().lastPathComponent, kind: .native, path: url.path))
            dismiss()
        }
    }

    private func chooseExe() {
        let p = NSOpenPanel()
        p.canChooseFiles = true
        p.directoryURL = Paths.bottles
        p.treatsFilePackagesAsDirectories = true
        if p.runModal() == .OK, let url = p.url {
            exePath = url.path
            exeName = url.deletingPathExtension().lastPathComponent
            if let b = Scanner.bottle(forPath: url.path), bottles.contains(b) { bottle = b }
        }
    }
}
