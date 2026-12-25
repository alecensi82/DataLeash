import SwiftUI

struct OverviewView: View {
    @EnvironmentObject var model: AppModel
    @Binding var section: MainSection?

    var body: some View {
        Page {
            hero
            HealthBanner()
            cards
            if model.isActive && model.currentProfile?.allowed.isEmpty == true {
                Notice(symbol: "info.circle.fill", tint: Theme.brand, title: "Nessuna app è consentita",
                       detail: "Con questo profilo la rete è bloccata per tutte le app.") {
                    Button("Scegli le app") { section = .apps }
                }
            }
            HStack(alignment: .top, spacing: 16) {
                topApps
                VStack(spacing: 16) {
                    networkBox
                    recentlyBlocked
                }
            }
        }
    }

    // MARK: - Interruttore

    private var hero: some View {
        HStack(spacing: 18) {
            PowerButton(active: model.isActive, size: 56) { model.toggleActive() }
            VStack(alignment: .leading, spacing: 4) {
                Text(model.isActive ? "DataLeash è accesa" : "DataLeash è spenta")
                    .font(.title2.weight(.semibold))
                Text(model.isActive
                     ? "Solo le app consentite nel profilo «\(model.currentProfile?.name ?? "")» possono usare la rete."
                     : "Nessuna app è bloccata. I consumi vengono comunque registrati.")
                    .foregroundStyle(.secondary)
                if let rule = model.settings.autoActivatedByRule.flatMap({ id in model.settings.rules.first { $0.id == id } }) {
                    Label("Attivata in automatico: \(rule.condition.label)", systemImage: "wand.and.stars")
                        .font(.caption)
                        .foregroundStyle(Theme.brand)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text("Adesso").font(.caption).foregroundStyle(.secondary)
                LiveRates().font(.callout.weight(.medium))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .fill(LinearGradient(colors: [(model.isActive ? Theme.allowed : Color.secondary).opacity(0.16), .clear],
                                 startPoint: .leading, endPoint: .trailing)))
        .modifier(CardBackground())
    }

    // MARK: - Schede

    private var cards: some View {
        let plan = model.planTotal
        let fmt = DateFormatter.localizedString(from: model.billingPeriodStart(), dateStyle: .medium, timeStyle: .none)
        return AdaptiveCards {
            StatCard(title: "Sessione",
                     value: model.session.start == nil ? "—" : Bytes.format(model.session.total.total),
                     subtitle: model.session.start.map { "Dal \(DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short))" } ?? "Parte quando accendi DataLeash",
                     symbol: "timer", tint: Theme.allowed)
            StatCard(title: "Oggi",
                     value: Bytes.format(model.todayTotal.total),
                     subtitle: "↓ \(Bytes.short(model.todayTotal.bytesIn))  ↑ \(Bytes.short(model.todayTotal.bytesOut))",
                     symbol: "calendar")
            StatCard(title: "Operatore attuale",
                     value: model.currentOperator?.displayName ?? (model.operatorLookupRunning ? "Rilevamento…" : "—"),
                     subtitle: model.currentOperator.map { op in
                        let p = model.operatorPeriodTotal(op).total
                        return "Oggi \(Bytes.short(model.operatorTotal(op.id, period: .today).total)) · \(op.planEnabled ? "periodo" : "mese") \(Bytes.short(p))" + (op.limitBytes > 0 ? " su \(Bytes.short(op.limitBytes))" : "")
                     } ?? "Sezione Operatori",
                     symbol: model.currentOperator?.symbol ?? "antenna.radiowaves.left.and.right",
                     tint: Theme.upload,
                     progress: model.currentOperator.flatMap { op in op.limitBytes > 0 ? Double(model.operatorPeriodTotal(op).total) / Double(op.limitBytes) : nil })
            StatCard(title: model.settings.planEnabled ? "Piano dati" : "Questo mese",
                     value: Bytes.format(plan.total),
                     subtitle: model.settings.limitBytes > 0
                        ? "su \(Bytes.format(model.settings.limitBytes)) · dal \(fmt)"
                        : "Dal \(fmt) · nessun limite",
                     symbol: "simcard",
                     tint: Theme.media,
                     progress: model.settings.limitBytes > 0 ? Double(plan.total) / Double(model.settings.limitBytes) : nil)
        }
    }

    // MARK: - App più attive

    private var topApps: some View {
        let today = model.todayTotals.sorted { $0.value.total > $1.value.total }.prefix(8)
        let maxValue = today.first?.value.total ?? 1
        return GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                if today.isEmpty {
                    Text("Nessun consumo registrato oggi.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
                ForEach(Array(today), id: \.key) { key, counter in
                    HStack(spacing: 10) {
                        AppIconView(key: key, size: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(model.knownApps[key]?.name ?? AppCatalog.shared.displayName(for: key, fallback: key))
                                    .lineLimit(1)
                                Spacer()
                                Text(Bytes.short(counter.total)).monospacedDigit().foregroundStyle(.secondary)
                            }
                            .font(.callout)
                            GeometryReader { geo in
                                Capsule().fill(Theme.brand.gradient)
                                    .frame(width: max(3, geo.size.width * CGFloat(Double(counter.total) / Double(max(maxValue, 1)))))
                            }
                            .frame(height: 4)
                        }
                    }
                }
                Button("Tutte le statistiche") { section = .stats }
                    .buttonStyle(.link)
            }
        } label: {
            Label("App che consumano di più oggi", systemImage: "flame")
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Rete

    private var networkBox: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                row("Connessione", model.network.isConnected ? model.network.interfaceLabel : "Nessuna")
                if model.network.ssid != nil || model.network.locationAuthorized {
                    row("Wi-Fi", model.network.ssid ?? "—")
                } else {
                    HStack {
                        Text("Wi-Fi").foregroundStyle(.secondary)
                        Spacer()
                        Button("Mostra il nome…") { model.network.requestLocationPermission() }
                            .buttonStyle(.link)
                            .help("macOS richiede il permesso di localizzazione per leggere il nome della rete.")
                    }
                }
                row("Rete a consumo", model.network.isExpensive ? "Sì" : "No")
                row("Modalità dati ridotti", model.network.isConstrained ? "Sì" : "No")
                row("Connessioni aperte", "\(model.openFlows)")
            }
            .font(.callout)
        } label: {
            Label("Rete", systemImage: "network")
        }
        .frame(width: 270)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).lineLimit(1)
        }
    }

    private var recentlyBlocked: some View {
        let blocked = model.knownApps.values
            .filter { $0.lastBlocked != nil }
            .sorted { ($0.lastBlocked ?? .distantPast) > ($1.lastBlocked ?? .distantPast) }
            .prefix(5)
        return GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                if blocked.isEmpty {
                    Text("Nessuna app bloccata finora.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                ForEach(Array(blocked)) { app in
                    HStack(spacing: 8) {
                        AppIconView(key: app.key, size: 18)
                        Text(app.name).lineLimit(1)
                        Spacer()
                        if let d = app.lastBlocked {
                            Text(When.ago(d)).foregroundStyle(.secondary).font(.caption)
                        }
                    }
                    .font(.callout)
                    .contextMenu { TemporaryAllowMenu(key: app.key) }
                }
            }
        } label: {
            Label("Bloccate di recente", systemImage: "hand.raised")
        }
        .frame(width: 270)
    }
}
