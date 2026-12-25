import SwiftUI

struct LimitsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Page {
            SectionIntro("Ricevi un avviso quando ti avvicini a una soglia e, se vuoi, blocca tutta la rete quando la superi.")

            if model.limitBlocking || model.limitOverrideActive {
                Notice(symbol: model.limitBlocking ? "hand.raised.fill" : "lock.open",
                       tint: model.limitBlocking ? Theme.blocked : Theme.warningFill,
                       title: model.limitBlocking ? "Un limite è stato superato: tutte le app sono bloccate" : "Blocco per limite sospeso fino a domani") {
                    if model.limitBlocking {
                        Button("Sblocca fino a domani") { model.overrideLimitsUntilTomorrow() }
                    } else {
                        Button("Riattiva blocco") {
                            model.settings.limitOverrideUntil = nil
                            model.checkLimits()
                        }
                    }
                }
            }

            if model.settings.limits.isEmpty {
                EmptyState(symbol: "hand.raised", title: "Nessun limite impostato",
                           detail: "Scegli quanti dati usare in un giorno, una settimana o un mese: DataLeash ti avvisa prima di arrivarci.") {
                    Button("Aggiungi un limite") { model.settings.limits.append(DataLimit()) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
            ForEach($model.settings.limits) { $limit in
                LimitEditor(limit: $limit) {
                    model.settings.limits.removeAll { $0.id == limit.id }
                    model.checkLimits()
                }
            }

            if !model.settings.limits.isEmpty {
                Button { model.settings.limits.append(DataLimit()) } label: { Label("Aggiungi limite", systemImage: "plus") }
            }

            Toggle("Conta solo i dati usati con DataLeash accesa", isOn: $model.settings.limitsOnlyWhenActive)
                .toggleStyle(TrailingSwitchStyle())
                .card(padding: 14)
                .onChange(of: model.settings.limitsOnlyWhenActive) { _ in model.checkLimits() }
        }
    }
}

struct LimitEditor: View {
    @EnvironmentObject var model: AppModel
    @Binding var limit: DataLimit
    let onDelete: () -> Void

    @State private var amountText = ""
    @State private var unit: Unit = .gb
    @State private var problem: String?
    @FocusState private var editing: Bool

    enum Unit: String, CaseIterable, Identifiable {
        case mb = "MB", gb = "GB"
        var id: String { rawValue }
        var multiplier: Double { self == .mb ? 1_000_000 : 1_000_000_000 }
    }

    var body: some View {
        let used = model.used(for: limit.period)
        let progress = limit.bytes > 0 ? Double(used) / Double(limit.bytes) : 0
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Toggle("", isOn: $limit.enabled).toggleStyle(.switch).labelsHidden()
                    Picker("", selection: $limit.period) {
                        ForEach(LimitPeriod.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                    TextField("Quantità", text: $amountText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .focused($editing)
                        .onSubmit(apply)
                    Picker("", selection: $unit) {
                        ForEach(Unit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 70)
                    .onChange(of: unit) { _ in apply() }
                    Spacer()
                    DeleteButton(label: "Elimina limite", question: "Eliminare questo limite?",
                                 message: "Non riceverai più avvisi per questa soglia. I consumi registrati restano.", action: onDelete)
                }
                if let problem {
                    Label("\(problem) Resta valido \(Bytes.format(limit.bytes)).", systemImage: "exclamationmark.circle.fill")
                        .font(Theme.status)
                        .foregroundStyle(Theme.blocked)
                }
                HStack(spacing: 18) {
                    Stepper("Avviso al \(limit.warnPercent)%", value: $limit.warnPercent, in: 10...99, step: 5)
                    Toggle("Blocca la rete al superamento", isOn: $limit.block)
                }
                HStack {
                    ProgressView(value: min(progress, 1))
                        .tint(progress >= 1 ? Theme.blocked : (progress * 100 >= Double(limit.warnPercent) ? Theme.warningFill : Theme.brand))
                    Text("\(Bytes.format(used)) su \(Bytes.format(limit.bytes))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear(perform: syncText)
        .onChange(of: amountText) { _ in apply() }
        .onChange(of: editing) { on in if !on && problem != nil { syncText() } }
        .onChange(of: limit) { _ in model.checkLimits() }
    }

    /// Legge i numeri all'italiana: la virgola separa i decimali e «1.000» vale mille. «1.5» resta uno e mezzo.
    static func parse(_ text: String) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.contains(",") || t.range(of: #"^\d{1,3}(\.\d{3})+$"#, options: .regularExpression) != nil {
            t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        }
        return t.range(of: #"^\d*\.?\d*$"#, options: .regularExpression) != nil ? Double(t) : nil
    }

    private func syncText() {
        if limit.bytes % 1_000_000_000 == 0 || limit.bytes >= 1_000_000_000 {
            unit = .gb
        } else {
            unit = .mb
        }
        let value = Double(limit.bytes) / unit.multiplier
        amountText = value == value.rounded() ? String(Int(value)) : String(format: "%.2f", locale: .current, value)
    }

    private func apply() {
        guard let value = Self.parse(amountText), value > 0 else {
            problem = "Scrivi un numero maggiore di zero, per esempio 1,5."
            return
        }
        guard value <= 1_000_000 else {
            problem = "Numero troppo grande."
            return
        }
        problem = nil
        let bytes = Int64(value * unit.multiplier)
        if bytes != limit.bytes { limit.bytes = bytes }
    }
}
