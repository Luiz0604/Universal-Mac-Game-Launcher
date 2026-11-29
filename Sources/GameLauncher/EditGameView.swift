import SwiftUI
import AppKit

struct EditGameView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft: Game
    @State private var newCollection = ""
    @State private var searchTerm: String
    @State private var suggestions: [String] = []
    @State private var results: [Covers.Online] = []
    @State private var searching = false
    @State private var searchError: String?
    @State private var shots: [URL] = []
    @State private var searched = false

    init(game: Game) {
        _draft = State(initialValue: game)
        _searchTerm = State(initialValue: game.name)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Geral") {
                    TextField("Nome", text: $draft.name)
                    Toggle("Favorito", isOn: $draft.isFavorite)
                    Picker("Status", selection: $draft.status) {
                        Text("Nenhum").tag(GameStatus?.none)
                        ForEach(GameStatus.allCases) { Text($0.label).tag(GameStatus?.some($0)) }
                    }
                }
                Section("O que é aberto") {
                    if draft.steamAppID != nil || draft.kind == .steam {
                        TextField("ID do jogo na Steam", text: Binding(
                            get: { draft.steamAppID ?? "" },
                            set: { draft.steamAppID = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0.trimmingCharacters(in: .whitespaces) }))
                    }
                    if draft.kind == .crossover {
                        Picker("Bottle", selection: Binding(get: { draft.bottle ?? "" }, set: { draft.bottle = $0.isEmpty ? nil : $0 })) {
                            ForEach(Scanner.bottleNames() + ((draft.bottle.map { [$0] } ?? []).filter { !Scanner.bottleNames().contains($0) }), id: \.self) { Text($0).tag($0) }
                        }
                    }
                    if draft.kind != .steam {
                        HStack {
                            Text(draft.path ?? (draft.steamAppID != nil ? String(localized: "(abre pela Steam do bottle)") : String(localized: "(nenhum arquivo escolhido)")))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Trocar arquivo…") { chooseTarget() }
                            if draft.path != nil && draft.steamAppID != nil {
                                Button("Limpar") { draft.path = nil }
                            }
                        }
                    }
                    if Scanner.isUninstalled(draft) {
                        Text("Não encontrei esse arquivo/pasta no disco.").font(.caption).foregroundStyle(.orange)
                    }
                }
                Section("Coleções") {
                    ForEach(store.allCollections, id: \.self) { c in
                        Toggle(c, isOn: Binding(
                            get: { draft.collections.contains(c) },
                            set: { on in
                                draft.collections.removeAll { $0 == c }
                                if on { draft.collections.append(c) }
                            }))
                    }
                    HStack {
                        TextField("Nova coleção", text: $newCollection).onSubmit(addNewCollection)
                        Button("Criar", action: addNewCollection).disabled(newCollection.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("Anotações") {
                    TextEditor(text: $draft.notes).frame(height: 70).font(.body)
                }
                Section("Capa") {
                    HStack(spacing: 12) {
                        CoverView(game: draft)
                            .frame(width: 138, height: 65).clipShape(RoundedRectangle(cornerRadius: 6))
                        Button("Escolher imagem…") { chooseImage() }
                        if draft.coverPath != nil { Button("Remover") { draft.coverPath = nil } }
                    }
                    HStack {
                        TextField("Digite o nome do jogo para pesquisar a capa", text: $searchTerm)
                            .onSubmit { Task { await searchOnline() } }
                        Button("Pesquisar") { Task { await searchOnline() } }
                            .disabled(searchTerm.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if searching { ProgressView().controlSize(.small) }
                    else if let e = searchError { Text("Não consegui pesquisar: \(e)").font(.caption).foregroundStyle(.red) }
                    else if searched && results.isEmpty { Text("Nada encontrado para “\(searchTerm)”. Tente outro nome (em inglês costuma achar mais).").font(.caption).foregroundStyle(.secondary) }
                    if !results.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], spacing: 8) {
                            ForEach(results) { r in
                                Button { Task { await pick(r) } } label: {
                                    VStack {
                                        RemoteImage(urls: r.thumbURLs, appID: String(r.id)) { Color.gray.opacity(0.2) }
                                            .frame(height: 56).clipShape(RoundedRectangle(cornerRadius: 4))
                                        Text(r.name).font(.caption2).lineLimit(1)
                                    }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                Section("Capturas de tela (\(shots.count))") {
                    if shots.isEmpty {
                        Text("Durante o jogo, aperte \\ ou = para tirar um print. Eles aparecem aqui.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], spacing: 8) {
                            ForEach(shots.prefix(12), id: \.self) { u in
                                Button { NSWorkspace.shared.open(u) } label: {
                                    Group {
                                        if let img = NSImage(contentsOf: u) { Image(nsImage: img).resizable().scaledToFill() }
                                        else { Color.gray.opacity(0.2) }
                                    }
                                    .frame(height: 70).clipShape(RoundedRectangle(cornerRadius: 5))
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Abrir") { NSWorkspace.shared.open(u) }
                                    Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                                    Button("Apagar", role: .destructive) { try? FileManager.default.trashItem(at: u, resultingItemURL: nil); shots.removeAll { $0 == u } }
                                }
                            }
                        }
                        if shots.count > 12 { Text("Mostrando as 12 mais novas.").font(.caption).foregroundStyle(.secondary) }
                    }
                    Button("Abrir pasta de capturas") {
                        try? FileManager.default.createDirectory(at: Shots.dir(for: draft), withIntermediateDirectories: true)
                        NSWorkspace.shared.open(Shots.dir(for: draft))
                    }
                }
                Section("Saves e backup") {
                    ForEach(draft.savePaths, id: \.self) { p in
                        HStack {
                            Text(p).font(.caption).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button { draft.savePaths.removeAll { $0 == p } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain)
                        }
                    }
                    ForEach(suggestions, id: \.self) { p in
                        HStack {
                            Text("Sugestão: \(p)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Usar") { draft.savePaths.append(p); suggestions.removeAll { $0 == p } }
                        }
                    }
                    HStack {
                        Button("Adicionar pasta…") { addFolder() }
                        Button("Fazer backup agora") { applyChanges(); store.backup(draft) }.disabled(draft.savePaths.isEmpty)
                        Button("Abrir pasta de backups") {
                            try? FileManager.default.createDirectory(at: Paths.backups, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(Paths.backups)
                        }
                    }
                    if let d = draft.lastBackup {
                        Text("Último backup: \(d.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Salvar") { applyChanges(); dismiss() }.keyboardShortcut(.defaultAction)
            }.padding()
        }
        .frame(width: 600, height: 700)
        .onAppear { suggestions = Backup.suggestions(for: draft); shots = Shots.list(for: draft) }
    }

    /// Copia só os campos editáveis (para não apagar o tempo de jogo, que muda sozinho).
    private func applyChanges() {
        let d = draft
        store.mutate(d.id) {
            $0.name = d.name; $0.isFavorite = d.isFavorite; $0.status = d.status; $0.notes = d.notes
            $0.steamAppID = d.steamAppID; $0.path = d.path; $0.bottle = d.bottle
            $0.collections = d.collections; $0.coverPath = d.coverPath; $0.savePaths = d.savePaths
        }
    }

    private func addNewCollection() {
        guard let n = store.createCollection(newCollection) else { return }
        if !draft.collections.contains(n) { draft.collections.append(n) }
        newCollection = ""
    }

    private func chooseImage() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        if p.runModal() == .OK, let url = p.url, let path = Covers.save(imageAt: url) { draft.coverPath = path }
    }

    private func chooseTarget() {
        let p = NSOpenPanel()
        p.canChooseFiles = true
        p.treatsFilePackagesAsDirectories = draft.kind == .crossover
        if draft.kind == .native {
            p.allowedContentTypes = [.applicationBundle]
            p.directoryURL = URL(fileURLWithPath: "/Applications")
        } else if let b = draft.bottle {
            p.directoryURL = Paths.bottles.appendingPathComponent(b)
        } else { p.directoryURL = Paths.bottles }
        if p.runModal() == .OK, let url = p.url {
            draft.path = url.path
            if draft.kind == .crossover, let b = Scanner.bottle(forPath: url.path), Scanner.bottleNames().contains(b) { draft.bottle = b }
        }
    }

    private func addFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false
        if let b = draft.bottle { p.directoryURL = Paths.bottles.appendingPathComponent(b) }
        if p.runModal() == .OK, let url = p.url, !draft.savePaths.contains(url.path) { draft.savePaths.append(url.path) }
    }

    private func searchOnline() async {
        searching = true; searched = false; searchError = nil
        do { results = try await Covers.search(searchTerm) }
        catch { results = []; searchError = error.localizedDescription }
        searching = false; searched = true
    }

    private func pick(_ r: Covers.Online) async {
        if let path = await Covers.download(r) { draft.coverPath = path; results = [] }
        else { searchError = String(localized: "não consegui baixar a imagem de “\(r.name)”. Tente outra.") }
    }
}
