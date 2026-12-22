import SwiftUI

struct OperatorsView: View {
    @EnvironmentObject var model: AppModel
    @State private var period: StatsPeriod = .month30

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeader(title: "Operatori",
                              subtitle: "DataLeash riconosce l'operatore di ogni connessione (fibra di casa, SIM in hotspot…) e tiene i consumi separati.")
                current
                totals
                ForEach(model.sortedOperators) { op in
                    OperatorCard(op: op, period: period)
                }
                if model.operatorStore.operators.isEmpty {
                    Text(model.settings.operatorLookup
                         ? "Nessun operatore rilevato finora."
                         : "Il rilevamento dell'operatore è spento nelle Impostazioni.")
                        .foregroundStyle(.secondary)
                }
                Text("L'operatore viene ricavato dall'IP pubblico (servizio ifconfig.co, in alternativa ipinfo.io). Alcuni operatori risultano col nome della rete che li ospita (es. un operatore virtuale appare come la rete madre): rinominali come preferisci.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
    }

    // MARK: - Operatore attuale

    private var current: some View {
        GroupBox {
            HStack(spacing: 14) {
                Image(systemName: model.currentOperator?.symbol ?? "questionmark.circle")
                    .font(.system(size: 28))
                    .foregroundStyle(Theme.brand)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 3) {
                    if let op = model.currentOperator {
                        Text(op.displayName).font(.title3.bold())
                        Text("\(op.org) · \(op.id)").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(model.operatorLookupRunning ? "Rilevamento in corso…" : "Operatore non rilevato")
                            .font(.title3.bold())
                    }
                    Text(connectionLine).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let op = model.currentOperator {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("Oggi \(Bytes.short(model.operatorTotal(op.id, period: .today).total))")
                        Text("Periodo \(Bytes.short(model.operatorPeriodTotal(op).total))")
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .monospacedDigit()
                }
                Button {
                    model.refreshOperator()
                } label: {
                    Label("Rileva", systemImage: "arrow.clockwise")
                }
                .disabled(model.operatorLookupRunning || !model.settings.operatorLookup)
            }
        } label: {
            Text("Connessione attuale")
        }
    }

    private var connectionLine: String {
        var parts: [String] = [model.network.isConnected ? model.network.interfaceLabel : "Nessuna connessione"]
        if let ssid = model.network.ssid { parts.append("«\(ssid)»") }
        if model.network.isExpensive { parts.append("rete a consumo") }
        if let d = model.operatorCheckedAt {
            parts.append("verificato alle \(DateFormatter.localizedString(from: d, dateStyle: .none, timeStyle: .short))")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Totale complessivo

    private var totals: some View {
        let (s, e) = model.dateRange(for: period)
        let perOperator = model.usage.operatorTotals(from: s, to: e)
        let all = model.usage.totals(from: s, to: e).values.reduce(ByteCounter(), +)
        let mobile = perOperator.filter { model.operatorStore.operators[$0.key]?.isMobile == true }
            .values.reduce(ByteCounter(), +)
        return VStack(alignment: .leading, spacing: 10) {
            Picker("Periodo", selection: $period) {
                ForEach(StatsPeriod.allCases.filter { $0 != .session && $0 != .plan }) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            HStack(alignment: .top, spacing: 12) {
                StatCard(title: "Traffico complessivo", value: Bytes.format(all.total),
                         subtitle: "↓ \(Bytes.short(all.bytesIn))  ↑ \(Bytes.short(all.bytesOut))",
                         symbol: "sum", tint: .secondary)
                StatCard(title: "Su reti mobili (SIM)", value: Bytes.format(mobile.total),
                         subtitle: "Operatori usati in hotspot o segnati come mobili",
                         symbol: "antenna.radiowaves.left.and.right", tint: .secondary)
                StatCard(title: "Operatori usati", value: "\(perOperator.keys.filter { $0 != NetOperator.unknownID }.count)",
                         subtitle: perOperator[NetOperator.unknownID].map { "Non riconosciuto: \(Bytes.short($0.total))" } ?? "Tutto il traffico è attribuito",
                         symbol: "building.2", tint: .secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct OperatorCard: View {
    @EnvironmentObject var model: AppModel
    let op: NetOperator
    let period: StatsPeriod

    @State private var name = ""
    @State private var planText = ""
    @State private var confirmForget = false

    var body: some View {
        let periodTotal = model.operatorPeriodTotal(op)
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: op.symbol)
                        .font(.title3)
                        .foregroundStyle(op.id == model.currentOperatorID ? Theme.brand : .secondary)
                        .frame(width: 28)
                    TextField(op.org, text: $name)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 240)
                        .onSubmit(saveName)
                    Text("\(op.org) · \(op.id)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if op.id == model.currentOperatorID {
                        Label("In uso", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.brand)
                    } else {
                        Text("Usato \(When.ago(op.lastSeen))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Menu {
                        Toggle("Rete mobile (SIM)", isOn: Binding(
                            get: { op.isMobile },
                            set: { v in model.updateOperator(op.id) { $0.isMobileOverride = v } }))
                        Divider()
                        Button("Dimentica operatore…") { confirmForget = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }

                HStack(spacing: 18) {
                    usage("Oggi", model.operatorTotal(op.id, period: .today))
                    usage(period.label, model.operatorTotal(op.id, period: period))
                    usage(op.planEnabled ? "Periodo piano" : "Questo mese", periodTotal)
                    Spacer()
                }

                HStack(spacing: 10) {
                    Toggle("Limite di dati", isOn: Binding(
                        get: { op.planEnabled },
                        set: { v in model.updateOperator(op.id) { $0.planEnabled = v } }))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    if op.planEnabled {
                        TextField("GB", text: $planText, prompt: Text("es. 50"))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 70)
                            .onSubmit(savePlan)
                        Text("GB")
                        Picker("si rinnova il giorno", selection: Binding(
                            get: { op.renewalDay },
                            set: { v in model.updateOperator(op.id) { $0.renewalDay = v } })) {
                            ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                        }
                        .fixedSize()
                    } else {
                        Text("Facoltativo: GB del piano e giorno di rinnovo")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if op.limitBytes > 0 {
                        let progress = Double(periodTotal.total) / Double(op.limitBytes)
                        ProgressView(value: min(progress, 1))
                            .tint(progress >= 1 ? Theme.blocked : (progress > 0.8 ? Theme.warning : Theme.brand))
                            .frame(width: 140)
                        Text("\(Int(progress * 100))% · restano \(Bytes.short(max(op.limitBytes - periodTotal.total, 0)))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
                if op.planEnabled {
                    Text("Periodo attuale: \(DateFormatter.localizedString(from: model.billingPeriodStart(renewalDay: op.renewalDay), dateStyle: .medium, timeStyle: .none)) – \(DateFormatter.localizedString(from: model.billingPeriodEnd(renewalDay: op.renewalDay), dateStyle: .medium, timeStyle: .none)) · avvisi all'80% e al 100%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            name = op.customName
            planText = op.planBytes > 0 ? trimmed(Double(op.planBytes) / 1_000_000_000) : ""
        }
        .onChange(of: name) { _ in saveName() }
        .onChange(of: planText) { _ in savePlan() }
        .confirmationDialog("Dimenticare \(op.displayName)?", isPresented: $confirmForget) {
            Button("Dimentica", role: .destructive) { model.forgetOperator(op.id) }
        } message: {
            Text("Nome e piano verranno cancellati. I consumi già registrati restano nelle statistiche.")
        }
    }

    private func usage(_ title: String, _ c: ByteCounter) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Bytes.short(c.total)).font(.callout.weight(.semibold)).monospacedDigit()
            InOutLabel(counter: c, font: .caption2)
        }
    }

    private func saveName() {
        guard name != op.customName else { return }
        model.updateOperator(op.id) { $0.customName = name }
    }

    private func savePlan() {
        let normalized = planText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let bytes: Int64
        if normalized.isEmpty {
            bytes = 0
        } else if let gb = Double(normalized), gb >= 0 {
            bytes = Int64(gb * 1_000_000_000)
        } else {
            return
        }
        guard bytes != op.planBytes else { return }
        model.updateOperator(op.id) { $0.planBytes = bytes }
    }

    private func trimmed(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}
