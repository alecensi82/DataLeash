import SwiftUI

/// Sezione "Rete di casa": chi è collegato alla rete locale e quanta banda usa la casa nel complesso.
struct HomeNetworkView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var lan: LANMonitor
    @State private var search = ""
    @State private var category: Category?
    @State private var sort: Sort = .address
    @State private var showOffline = false
    @State private var renaming: LANDevice?
    @State private var newName = ""

    enum Sort: String, CaseIterable, Identifiable {
        case name = "Nome", address = "Indirizzo", latency = "Tempo di risposta"
        var id: String { rawValue }
    }

    enum Category: String, CaseIterable, Identifiable {
        case network = "Rete", personal = "Computer e telefoni", media = "TV e audio", smart = "Casa smart", other = "Altri"
        var id: String { rawValue }

        init(_ kind: LANDeviceKind) {
            switch kind {
            case .router, .nas, .printer: self = .network
            case .computer, .phone, .tablet, .watch: self = .personal
            case .tv, .speaker, .console: self = .media
            case .camera, .light, .plug, .smartHome: self = .smart
            case .unknown: self = .other
            }
        }

        var tint: Color {
            switch self {
            case .network: return Theme.brand
            case .personal: return Theme.upload
            case .media: return Theme.media
            case .smart: return Theme.allowed
            case .other: return .secondary
            }
        }
    }

    private var matching: [LANDevice] {
        lan.devices.filter { d in
            search.isEmpty || [d.name, d.detail, d.ip, d.mac ?? ""].contains { $0.localizedCaseInsensitiveContains(search) }
        }
        .sorted { a, b in
            switch sort {
            case .name:
                let r = a.name.localizedStandardCompare(b.name)
                if r != .orderedSame { return r == .orderedAscending }
            case .latency:
                let x = a.latency ?? .greatestFiniteMagnitude, y = b.latency ?? .greatestFiniteMagnitude
                if x != y { return x < y }
            case .address: break
            }
            return LANScanner.number(a.ip) < LANScanner.number(b.ip)
        }
    }

    var body: some View {
        Page {
            SectionIntro("I dispositivi collegati alla tua rete e quanta banda usa la casa nel complesso.")
            if !model.network.isConnected {
                Notice(symbol: "wifi.slash", tint: Theme.warning, title: "Nessuna connessione",
                       detail: "Collegati alla rete di casa per vedere i dispositivi.") {}
            } else if !lan.allowed {
                Notice(symbol: "personalhotspot", tint: Theme.warning, title: "Non disponibile su questa rete",
                       detail: "Sei su un hotspot o su una rete a consumo o con dati ridotti: l'analisi riparte quando torni sulla rete di casa.") {}
            } else {
                problemNotice
                if lan.devices.isEmpty && !lan.knownNetwork { intro } else { content }
            }
        }
        .onAppear { lan.appear() }
        .onDisappear { lan.disappear() }
        .alert("Rinomina dispositivo", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { d in
            TextField(d.autoName ?? "Nome", text: $newName)
            Button("Salva") { lan.rename(d.id, to: newName) }
            Button("Annulla", role: .cancel) {}
        } message: { _ in
            Text("Lascia vuoto per tornare al nome automatico.")
        }
    }

    // MARK: - Avvisi

    @ViewBuilder private var problemNotice: some View {
        switch lan.problem {
        case .notPermitted:
            Notice(symbol: "lock.shield", tint: Theme.warning, title: "Serve l'accesso alla rete locale",
                   detail: "Attiva DataLeash in Impostazioni di Sistema → Privacy e sicurezza → Rete locale, poi riprova.") {
                Button("Apri Impostazioni") { SystemSettings.openLocalNetwork() }
                Button("Riprova") { lan.scanNow() }
            }
        case .noNetwork:
            Notice(symbol: "questionmark.circle", tint: Theme.warning, title: "Rete non riconosciuta",
                   detail: "Non trovo il router di questa rete.") { Button("Riprova") { lan.scanNow() } }
        case nil:
            EmptyView()
        }
    }

    /// Rete mai analizzata: si parte solo su richiesta (potrebbe non essere la rete di casa).
    private var intro: some View {
        EmptyState(symbol: "wifi.router", title: "Cerca i dispositivi di questa rete",
                   detail: "DataLeash chiede a ogni indirizzo della rete se c'è qualcuno. Nessun dato esce dalla rete locale. Fallo solo sulla tua rete: la prossima volta partirà da sola quando apri questa sezione.\nLa prima volta macOS chiede il permesso di accedere alla rete locale.") {
            Button { lan.scanNow() } label: {
                if lan.scanning { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Ricerca in corso…") } } else { Text("Cerca dispositivi") }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(lan.scanning)
        }
    }

    // MARK: - Contenuto

    @ViewBuilder private var content: some View {
        let all = matching
        let online = all.filter(\.online), offline = all.filter { !$0.online && (category == nil || Category($0.kind) == category) }
        houseCard
        listHeader
        filters(online)
        ForEach(Category.allCases.filter { category == nil || category == $0 }) { c in
            let items = online.filter { Category($0.kind) == c }
            if !items.isEmpty { group(c.rawValue, items) }
        }
        if online.allSatisfy({ category != nil && Category($0.kind) != category }) && offline.isEmpty {
            Text(lan.scanning ? "Ricerca in corso…" : "Nessun dispositivo corrisponde.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 80)
        }
        if !offline.isEmpty { offlineGroup(offline) }
        Toggle(isOn: $lan.notifyNew) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Avvisami quando si collega un dispositivo nuovo")
                Text("Controlla questa rete ogni 15 minuti, anche a finestra chiusa. I telefoni che cambiano indirizzo privato possono risultare nuovi.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(TrailingSwitchStyle())
        .card(padding: 14)
    }

    private var listHeader: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(countText).font(.title3.weight(.semibold))
                Text(lan.scanning ? "Ricerca in corso…" : lan.lastScan.map { "Aggiornato \(When.ago($0))" } ?? " ")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .layoutPriority(1)
            Spacer(minLength: 8)
            SearchField(prompt: "Cerca", text: $search).frame(maxWidth: 200)
            Menu {
                Picker("Ordina per", selection: $sort) { ForEach(Sort.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.inline)
            } label: { Image(systemName: "arrow.up.arrow.down") }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Ordina per \(sort.rawValue.lowercased())")
                .accessibilityLabel("Ordina")
            Button { lan.scanNow() } label: { Label("Aggiorna", systemImage: "arrow.clockwise") }
                .disabled(lan.scanning)
                .fixedSize()
        }
    }

    private func filters(_ online: [LANDevice]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: "Tutti", count: online.count, selected: category == nil) { category = nil }
                ForEach(Category.allCases) { c in
                    let n = online.filter { Category($0.kind) == c }.count
                    if n > 0 || category == c {
                        Chip(title: c.rawValue, count: n, selected: category == c) { category = category == c ? nil : c }
                    }
                }
            }
            .padding(1)
        }
    }

    private var countText: String {
        let n = lan.devices.filter(\.online).count
        return n == 1 ? "1 dispositivo collegato" : "\(n) dispositivi collegati"
    }

    private func group(_ title: String, _ items: [LANDevice]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(.secondary)
            grid(items)
        }
    }

    private func offlineGroup(_ items: [LANDevice]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.15)) { showOffline.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).rotationEffect(.degrees(offlineOpen ? 90 : 0))
                    Text("Non collegati").font(.headline)
                    Text("\(items.count)").monospacedDigit()
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if offlineOpen { grid(items) }
        }
    }

    /// Durante una ricerca i non collegati si vedono comunque.
    private var offlineOpen: Bool { showOffline || !search.isEmpty }

    private func grid(_ items: [LANDevice]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 10)], spacing: 10) {
            ForEach(items) { tile($0) }
        }
    }

    private func tile(_ d: LANDevice) -> some View {
        HStack(spacing: 11) {
            IconTile(symbol: d.kind.symbol, tint: d.online ? Category(d.kind).tint : .secondary, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(d.name).fontWeight(.medium).truncationMode(.middle)
                Text(d.detail).font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(d.ip).monospacedDigit().foregroundStyle(.secondary).textSelection(.enabled)
                    Spacer(minLength: 0)
                    if d.online {
                        if let w = d.wifi {
                            Label(w ? "Wi-Fi" : "Cavo", systemImage: w ? "wifi" : "cable.connector")
                                .labelStyle(TightLabelStyle())
                                .foregroundStyle(.secondary)
                        }
                        latency(d)
                    } else {
                        Text("Visto \(When.ago(d.lastSeen))").foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu { actions(d) } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .tint(.secondary)
                .frame(width: 20)
                .accessibilityLabel("Opzioni per \(d.name)")
        }
        .card(padding: 11)
        .opacity(d.online ? 1 : 0.7)
        .contextMenu { actions(d) }
        .help("\(d.name)\n\(d.mac.map { "Indirizzo fisico: \($0)\n" } ?? "")Visto la prima volta \(When.ago(d.firstSeen))")
    }

    @ViewBuilder private func latency(_ d: LANDevice) -> some View {
        if let ms = d.latency {
            Text(ms < 1 ? "<1 ms" : "\(Int(ms.rounded())) ms")
                .monospacedDigit()
                .fontWeight(.medium)
                .foregroundStyle(ms >= 200 ? Theme.warning : Theme.allowed)
                .help("Tempo di risposta dentro la rete di casa. I dispositivi in risparmio energetico rispondono più lentamente.")
        }
    }

    // MARK: - Velocità della casa

    private var houseCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Internet in questo momento").font(.headline)
                Spacer()
                if let name = lan.routerName, lan.house != nil {
                    Text("Misurato da \(name)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if let h = lan.house {
                let mine = macRates
                HStack(alignment: .top, spacing: 24) {
                    direction("Scaricamento", "arrow.down", Theme.download, total: h.rateIn, mac: mine.0)
                    direction("Invio", "arrow.up", Theme.upload, total: h.rateOut, mac: mine.1)
                }
                Text("Valori indicativi: router e Mac misurano in momenti leggermente diversi. Il consumo di ogni singolo dispositivo non è visibile da qui.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if lan.router == .unsupported {
                Text("Questo router non comunica la velocità totale. L'elenco dei dispositivi funziona comunque.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Lettura dal router…").font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Totale della casa e, sotto, quanta parte è di questo Mac.
    private func direction(_ title: String, _ symbol: String, _ color: Color, total: Double, mac: Double) -> some View {
        let share = total > 0 ? min(mac / total, 1) : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                IconTile(symbol: symbol, tint: color, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(Bytes.rate(total)).font(.system(size: 24, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.18))
                    Capsule().fill(color).frame(width: share > 0 ? max(6, geo.size.width * share) : 0)
                }
            }
            .frame(height: 6)
            HStack {
                Text("Questo Mac \(Bytes.rate(mac))")
                Spacer(minLength: 4)
                Text("Altri \(Bytes.rate(max(0, total - mac)))")
            }
            .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Media degli ultimi secondi: il router aggiorna i suoi valori più lentamente del Mac.
    private var macRates: (Double, Double) {
        let s = model.rateHistory.suffix(3)
        guard !s.isEmpty else { return (0, 0) }
        return (s.map(\.bytesIn).reduce(0, +) / Double(s.count), s.map(\.bytesOut).reduce(0, +) / Double(s.count))
    }

    @ViewBuilder private func actions(_ d: LANDevice) -> some View {
        Button("Rinomina…") { newName = d.customName ?? ""; renaming = d }
        Divider()
        Button("Copia indirizzo IP") { copy(d.ip) }
        if let mac = d.mac { Button("Copia indirizzo fisico") { copy(mac) } }
        if !d.online {
            Divider()
            Button("Rimuovi dall'elenco") { lan.forget(d.id) }
        }
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}
