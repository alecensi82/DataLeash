import SwiftUI

struct LimitsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeader(title: "Limiti",
                              subtitle: "Ricevi un avviso quando ti avvicini a una soglia e, se vuoi, blocca tutta la rete quando la superi.")

                if model.limitBlocking || model.limitOverrideActive {
                    HStack {
                        Image(systemName: model.limitBlocking ? "hand.raised.fill" : "lock.open")
                            .foregroundStyle(model.limitBlocking ? Theme.blocked : Theme.warning)
                        Text(model.limitBlocking
                             ? "Un limite è stato superato: tutte le app sono bloccate."
                             : "Blocco per limite sospeso fino a domani.")
                        Spacer()
                        if model.limitBlocking {
                            Button("Sblocca fino a domani") { model.overrideLimitsUntilTomorrow() }
                        } else {
                            Button("Riattiva blocco") {
                                model.settings.limitOverrideUntil = nil
                                model.checkLimits()
                            }
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill((model.limitBlocking ? Theme.blocked : Theme.warning).opacity(0.10)))
                }

                Toggle("Conta solo i dati usati con DataLeash accesa", isOn: $model.settings.limitsOnlyWhenActive)
                    .onChange(of: model.settings.limitsOnlyWhenActive) { _ in model.checkLimits() }

                if model.settings.limits.isEmpty {
                    Text("Nessun limite impostato.").foregroundStyle(.secondary)
                }
                ForEach($model.settings.limits) { $limit in
                    LimitEditor(limit: $limit) {
                        model.settings.limits.removeAll { $0.id == limit.id }
                        model.checkLimits()
                    }
                }

                Button {
                    model.settings.limits.append(DataLimit())
                } label: {
                    Label("Aggiungi limite", systemImage: "plus.circle.fill")
                }
            }
            .padding(24)
        }
    }
}

struct LimitEditor: View {
    @EnvironmentObject var model: AppModel
    @Binding var limit: DataLimit
    let onDelete: () -> Void

    @State private var amountText = ""
    @State private var unit: Unit = .gb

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
                        .onSubmit(apply)
                    Picker("", selection: $unit) {
                        ForEach(Unit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 70)
                    .onChange(of: unit) { _ in apply() }
                    Spacer()
                    Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                }
                HStack(spacing: 18) {
                    Stepper("Avviso al \(limit.warnPercent)%", value: $limit.warnPercent, in: 10...99, step: 5)
                    Toggle("Blocca la rete al superamento", isOn: $limit.block)
                }
                HStack {
                    ProgressView(value: min(progress, 1))
                        .tint(progress >= 1 ? Theme.blocked : (progress * 100 >= Double(limit.warnPercent) ? Theme.warning : Theme.brand))
                    Text("\(Bytes.format(used)) su \(Bytes.format(limit.bytes))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear(perform: syncText)
        .onChange(of: amountText) { _ in apply() }
        .onChange(of: limit) { _ in model.checkLimits() }
    }

    private func syncText() {
        if limit.bytes % 1_000_000_000 == 0 || limit.bytes >= 1_000_000_000 {
            unit = .gb
        } else {
            unit = .mb
        }
        let value = Double(limit.bytes) / unit.multiplier
        amountText = value == value.rounded() ? String(Int(value)) : String(format: "%.2f", value)
    }

    private func apply() {
        let normalized = amountText.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value > 0 else { return }
        let bytes = Int64(value * unit.multiplier)
        if bytes != limit.bytes { limit.bytes = bytes }
    }
}
