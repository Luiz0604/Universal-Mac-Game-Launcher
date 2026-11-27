import SwiftUI
import Charts

struct StatsView: View {
    @EnvironmentObject var store: GameStore

    private struct Bar: Identifiable { let id = UUID(); let label: String; let hours: Double; let group: String }

    private var played: [Game] { store.games.filter { $0.playSeconds >= 60 } }
    private var neverOpened: [Game] { store.games.filter { $0.playSeconds < 60 && $0.lastPlayed == nil } }
    private var totalHours: Double { store.games.reduce(0) { $0 + $1.playSeconds } / 3600 }

    private var topGames: [Bar] {
        played.sorted { $0.playSeconds > $1.playSeconds }.prefix(10)
            .map { Bar(label: $0.name, hours: $0.playSeconds / 3600, group: $0.kind.label) }
    }

    private var byPlatform: [Bar] {
        GameKind.allCases.map { k in
            Bar(label: k.label, hours: store.games.filter { $0.kind == k }.reduce(0) { $0 + $1.playSeconds } / 3600, group: k.label)
        }.filter { $0.hours > 0 }
    }

    /// Últimas 8 semanas (segunda a domingo), somando o tempo registrado por dia.
    private var byWeek: [Bar] {
        var cal = Calendar.current
        cal.firstWeekday = 2
        let now = Date()
        return (0..<8).reversed().compactMap { back -> Bar? in
            guard let ref = cal.date(byAdding: .weekOfYear, value: -back, to: now),
                  let week = cal.dateInterval(of: .weekOfYear, for: ref) else { return nil }
            var secs = 0.0
            for d in 0..<7 {
                guard let day = cal.date(byAdding: .day, value: d, to: week.start) else { continue }
                let key = Days.key(day)
                secs += store.games.reduce(0) { $0 + ($1.dailySeconds[key] ?? 0) }
            }
            let f = DateFormatter(); f.dateFormat = "dd/MM"
            return Bar(label: f.string(from: week.start), hours: secs / 3600, group: "Semana")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 14) {
                    card("Horas jogadas", hoursText(totalHours), "clock.fill")
                    card("Jogos na biblioteca", "\(store.games.count)", "square.grid.2x2.fill")
                    card("Já jogados", "\(store.games.count - neverOpened.count)", "play.circle.fill")
                    card("Nunca abertos", "\(neverOpened.count)", "moon.zzz.fill")
                }

                section("Horas por jogo (10 mais jogados)") {
                    if topGames.isEmpty { empty("Ainda não há horas registradas. Elas começam a contar quando você abre um jogo.") }
                    else {
                        Chart(topGames) { b in
                            BarMark(x: .value("Horas", b.hours), y: .value("Jogo", b.label))
                                .foregroundStyle(by: .value("Plataforma", b.group))
                                .annotation(position: .trailing) { Text(hoursText(b.hours)).font(.caption).foregroundStyle(.secondary) }
                        }
                        .chartYScale(domain: topGames.map(\.label))
                        .frame(height: CGFloat(topGames.count) * 32 + 30)
                    }
                }

                section("Horas por semana (últimas 8)") {
                    Chart(byWeek) { b in
                        BarMark(x: .value("Semana", b.label), y: .value("Horas", b.hours))
                            .foregroundStyle(Color.accentColor)
                            .annotation(position: .top) { if b.hours > 0 { Text(hoursText(b.hours)).font(.caption2).foregroundStyle(.secondary) } }
                    }
                    .chartXScale(domain: byWeek.map(\.label))
                    .frame(height: 200)
                    Text("O histórico por semana começou a ser guardado quando este recurso foi adicionado; horas mais antigas só entram no total.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                section("Horas por plataforma") {
                    if byPlatform.isEmpty { empty("Sem dados ainda.") }
                    else {
                        HStack(spacing: 24) {
                            Chart(byPlatform) { b in
                                SectorMark(angle: .value("Horas", b.hours), innerRadius: .ratio(0.55), angularInset: 2)
                                    .foregroundStyle(by: .value("Plataforma", b.label))
                            }
                            .frame(width: 220, height: 220)
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(byPlatform) { b in
                                    HStack { Text(b.label).bold(); Spacer(); Text(hoursText(b.hours)).foregroundStyle(.secondary) }
                                        .frame(width: 220)
                                }
                            }
                            Spacer()
                        }
                    }
                }

                section("Nunca abertos (\(neverOpened.count))") {
                    if neverOpened.isEmpty { empty("Você já abriu todos os jogos. 🎉") }
                    else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), alignment: .leading)], alignment: .leading, spacing: 8) {
                            ForEach(neverOpened.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { g in
                                Button { store.play(g) } label: {
                                    Label(g.name, systemImage: g.kind.symbol).lineLimit(1)
                                }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func hoursText(_ h: Double) -> String {
        let m = Int((h * 60).rounded())
        if m < 60 { return "\(m) min" }
        return String(format: "%d h %02d min", m / 60, m % 60)
    }

    private func card(_ title: LocalizedStringKey, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title.bold())
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    private func section<C: View>(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold())
            content()
        }
    }

    private func empty(_ text: LocalizedStringKey) -> some View { Text(text).foregroundStyle(.secondary) }
}
