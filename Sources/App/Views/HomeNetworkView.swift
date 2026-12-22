import SwiftUI

/// Sezione "Rete di casa": chi è collegato alla rete locale e quanta banda usa la casa nel complesso.
struct HomeNetworkView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var lan: LANMonitor
    @State private var search = ""
    @State private var showOffline = true
    @State private var sortOrder = [KeyPathComparator(\Row.order), KeyPathComparator(\Row.ipNumber)]
    @State private var renaming: LANDevice?
    @State private var newName = ""

    struct Row: Identifiable {
        let device: LANDevice
        var id: String { device.id }
        var name: String { device.name.lowercased() }
        var ipNumber: UInt32 { LANScanner.number(device.ip) }
        var latency: Double { device.latency ?? .greatestFiniteMagnitude }
        /// Prima il router e questo Mac, poi i collegati, infine gli assenti.
        var order: Int { !device.online ? 3 : device.kind == .router ? 0 : device.isThisMac ? 1 : 2 }
    }

    private var rows: [Row] {
        lan.devices
            .filter { showOffline || $0.online }
            .filter { d in
                search.isEmpty || [d.name, d.detail, d.ip, d.mac ?? ""].contains { $0.localizedCaseInsensitiveContains(search) }
            }
            .map(Row.init)
            .sorted(using: sortOrder)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Rete di casa", subtitle: "I dispositivi collegati alla tua rete e quanta banda usa la casa nel complesso.")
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
        .padding(24)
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
        VStack(spacing: 14) {
            Image(systemName: "wifi.router").font(.system(size: 38)).foregroundStyle(Theme.brand)
            Text("Cerca i dispositivi di questa rete").font(.headline)
            Text("DataLeash chiede a ogni indirizzo della rete se c'è qualcuno. Nessun dato esce dalla rete locale. Fallo solo sulla tua rete: la prossima volta partirà da sola quando apri questa sezione.\nLa prima volta macOS chiede il permesso di accedere alla rete locale.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            Button { lan.scanNow() } label: {
                if lan.scanning { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Ricerca in corso…") } } else { Text("Cerca dispositivi") }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(lan.scanning)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card()
    }

    // MARK: - Contenuto

    @ViewBuilder private var content: some View {
        houseCard
        HStack(spacing: 14) {
            Text(countText).font(.headline)
            if lan.scanning {
                ProgressView().controlSize(.small)
            } else if let d = lan.lastScan {
                Text("Aggiornato \(When.ago(d))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("Mostra non collegati", isOn: $showOffline).toggleStyle(.checkbox)
            TextField("Cerca", text: $search).textFieldStyle(.roundedBorder).frame(width: 140)
            Button("Scansiona") { lan.scanNow() }.disabled(lan.scanning)
        }
        table
        Toggle(isOn: $lan.notifyNew) {
            Text("Avvisami quando si collega un dispositivo nuovo")
            Text("Controlla questa rete ogni 15 minuti, anche a finestra chiusa. I telefoni che cambiano indirizzo privato possono risultare nuovi.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .toggleStyle(.checkbox)
    }

    private var countText: String {
        let n = lan.devices.filter(\.online).count
        return n == 1 ? "1 dispositivo collegato" : "\(n) dispositivi collegati"
    }

    private var houseCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Internet in questo momento", systemImage: "house").font(.headline)
                Spacer()
                if let name = lan.routerName, lan.house != nil {
                    Text("Misurato da \(name)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if let h = lan.house {
                let mine = macRates
                HStack(spacing: 0) {
                    rates("Tutta la casa", h.rateIn, h.rateOut)
                    Divider().frame(height: 44)
                    rates("Questo Mac", mine.0, mine.1).padding(.leading, 16)
                    Divider().frame(height: 44)
                    rates("Altri dispositivi", max(0, h.rateIn - mine.0), max(0, h.rateOut - mine.1)).padding(.leading, 16)
                }
                Text("Valori indicativi: router e Mac misurano in momenti leggermente diversi. Il consumo di ogni singolo dispositivo non è visibile da qui.")
                    .font(.caption).foregroundStyle(.secondary)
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

    /// Media degli ultimi secondi: il router aggiorna i suoi valori più lentamente del Mac.
    private var macRates: (Double, Double) {
        let s = model.rateHistory.suffix(3)
        guard !s.isEmpty else { return (0, 0) }
        return (s.map(\.bytesIn).reduce(0, +) / Double(s.count), s.map(\.bytesOut).reduce(0, +) / Double(s.count))
    }

    private func rates(_ title: String, _ i: Double, _ o: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Label(Bytes.rate(i), systemImage: "arrow.down").foregroundStyle(Theme.download).font(.system(size: 16, weight: .semibold))
            Label(Bytes.rate(o), systemImage: "arrow.up").foregroundStyle(Theme.upload).font(.callout)
        }
        .labelStyle(TightLabelStyle())
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var table: some View {
        let rows = rows
        return Table(rows, sortOrder: $sortOrder) {
            TableColumn("Dispositivo", value: \.name) { row in
                HStack(spacing: 10) {
                    Image(systemName: row.device.kind.symbol)
                        .font(.system(size: 15))
                        .foregroundStyle(row.device.online ? Theme.brand : Color.secondary)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(row.device.name).lineLimit(1)
                        Text(row.device.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(height: 32)
                .opacity(row.device.online ? 1 : 0.6)
                .contextMenu { actions(row.device) }
            }
            .width(min: 200, ideal: 290)
            TableColumn("Indirizzo", value: \.ipNumber) { row in
                Text(row.device.ip).monospacedDigit().foregroundStyle(.secondary).textSelection(.enabled)
                    .help(row.device.mac.map { "Indirizzo fisico: \($0)" } ?? "")
            }
            .width(min: 100, ideal: 115)
            TableColumn("Risposta", value: \.latency) { row in latency(row.device) }
                .width(min: 70, ideal: 80)
            TableColumn("Stato", value: \.order) { row in
                HStack(spacing: 6) {
                    Circle().fill(row.device.online ? Theme.allowed : Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
                    Text(row.device.online ? (row.device.wifi.map { $0 ? "Wi-Fi" : "Cavo" } ?? "Collegato") : When.ago(row.device.lastSeen)).foregroundStyle(.secondary).lineLimit(1)
                }
                .help("Visto la prima volta \(When.ago(row.device.firstSeen)). Quando un dispositivo si scollega può volerci qualche minuto prima di vederlo qui.")
            }
            .width(min: 95, ideal: 110)
            TableColumn("") { row in
                Menu { actions(row.device) } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 22)
                    .accessibilityLabel("Opzioni per \(row.device.name)")
            }
            .width(28)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.hairline))
        .overlay {
            if rows.isEmpty { Text(lan.scanning ? "Ricerca in corso…" : "Nessun dispositivo corrisponde.").foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private func latency(_ d: LANDevice) -> some View {
        if let ms = d.latency {
            Text(ms < 1 ? "<1 ms" : "\(Int(ms.rounded())) ms")
                .monospacedDigit()
                .foregroundStyle(ms >= 200 ? Theme.warning : .primary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help("Tempo di risposta dentro la rete di casa. I dispositivi in risparmio energetico rispondono più lentamente.")
        } else {
            Text("—").foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help(d.isThisMac || !d.online ? "" : "È collegato, ma non risponde alle richieste di misura.")
        }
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
