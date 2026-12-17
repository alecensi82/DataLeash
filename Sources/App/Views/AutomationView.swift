import SwiftUI

struct AutomationView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeader(title: "Attivazione automatica",
                              subtitle: "DataLeash si accende da sola quando ti colleghi a una rete che consuma il piano dati.")

                GroupBox {
                    HStack(spacing: 18) {
                        status("Rete", model.network.isConnected ? model.network.interfaceLabel : "Nessuna", "network")
                        status("Wi-Fi", model.network.ssid ?? "—", "wifi")
                        status("A consumo", model.network.isExpensive ? "Sì" : "No", "personalhotspot")
                        status("Dati ridotti", model.network.isConstrained ? "Sì" : "No", "tortoise")
                        Spacer()
                    }
                    .padding(6)
                } label: {
                    Text("Rete attuale")
                }

                if model.settings.rules.contains(where: { $0.condition == .ssid }) && !model.network.locationAuthorized {
                    HStack {
                        Image(systemName: "location.slash").foregroundStyle(.orange)
                        Text("Per leggere il nome della rete Wi-Fi macOS richiede il permesso di localizzazione.")
                        Spacer()
                        Button("Concedi permesso") { model.network.requestLocationPermission() }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
                }

                ForEach($model.settings.rules) { $rule in
                    RuleEditor(rule: $rule, matches: model.ruleMatches(rule)) {
                        model.settings.rules.removeAll { $0.id == rule.id }
                    }
                }

                Button {
                    model.settings.rules.append(AutoRule(profileID: model.settings.currentProfileID))
                } label: {
                    Label("Aggiungi regola", systemImage: "plus.circle.fill")
                }

                Toggle("Spegni DataLeash quando la rete non corrisponde più", isOn: $model.settings.autoOff)
                Text("Le regole vengono valutate in ordine a ogni cambio di rete. Se spegni DataLeash a mano, resta spenta fino al prossimo cambio di rete.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Valuta adesso") { model.evaluateAutomation() }
            }
            .padding(24)
        }
    }

    private func status(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium))
        }
    }
}

struct RuleEditor: View {
    @EnvironmentObject var model: AppModel
    @Binding var rule: AutoRule
    let matches: Bool
    let onDelete: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Toggle("", isOn: $rule.enabled).toggleStyle(.switch).labelsHidden()
                    Picker("Quando", selection: $rule.condition) {
                        ForEach(AutoCondition.allCases) { c in
                            Label(c.label, systemImage: c.symbol).tag(c)
                        }
                    }
                    .frame(maxWidth: 320)
                    Spacer()
                    if matches {
                        Label("Corrisponde ora", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.allowed)
                    }
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
                if rule.condition == .ssid {
                    HStack {
                        TextField("Nomi delle reti (separati da virgola)", text: $rule.ssid)
                            .textFieldStyle(.roundedBorder)
                        if let ssid = model.network.ssid {
                            Button("Usa «\(ssid)»") {
                                rule.ssid = rule.ssid.isEmpty ? ssid : rule.ssid + ", " + ssid
                            }
                        }
                    }
                }
                Picker("Con il profilo", selection: $rule.profileID) {
                    Text("Profilo corrente").tag(UUID?.none)
                    ForEach(model.settings.profiles) { p in
                        Text(p.name).tag(UUID?.some(p.id))
                    }
                }
                .frame(maxWidth: 320)
            }
            .padding(6)
        }
    }
}
