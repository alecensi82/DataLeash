import SwiftUI

struct AutomationView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Page {
            SectionIntro("DataLeash si accende da sola quando ti colleghi alle reti che scegli, per esempio l'hotspot del telefono.")

            GroupBox {
                AdaptiveCards(minWidth: 110) {
                    status("Rete", model.network.isConnected ? model.network.interfaceLabel : "Nessuna", "network")
                    status("Wi-Fi", model.network.ssid ?? "—", "wifi")
                    status("A consumo", model.network.isExpensive ? "Sì" : "No", "personalhotspot")
                    status("Dati ridotti", model.network.isConstrained ? "Sì" : "No", "tortoise")
                }
            } label: {
                Text("Rete attuale")
            }

            if model.settings.rules.contains(where: { $0.condition == .ssid }) && !model.network.locationAuthorized {
                Notice(symbol: "location.slash", tint: Theme.warningFill, title: "Serve il permesso di localizzazione",
                       detail: "macOS lo richiede per leggere il nome della rete Wi-Fi.") {
                    Button("Concedi permesso") { model.network.requestLocationPermission() }
                }
            }

            ForEach($model.settings.rules) { $rule in
                RuleEditor(rule: $rule, matches: model.ruleMatches(rule)) {
                    model.settings.rules.removeAll { $0.id == rule.id }
                }
            }

            if model.settings.rules.isEmpty {
                EmptyState(symbol: "wand.and.stars", title: "Nessuna regola",
                           detail: "Crea una regola e DataLeash si accenderà da sola, per esempio quando usi il telefono in hotspot.") {
                    Button("Crea la prima regola", action: addRule).buttonStyle(.borderedProminent).controlSize(.large)
                }
            } else {
                HStack {
                    Button(action: addRule) { Label("Aggiungi regola", systemImage: "plus") }
                    Button("Valuta adesso") { model.evaluateAutomation() }
                }
            }

            Toggle(isOn: $model.settings.autoOff) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spegni DataLeash quando la rete non corrisponde più")
                    Text("Le regole vengono valutate in ordine a ogni cambio di rete. Se spegni DataLeash a mano, resta spenta fino al prossimo cambio di rete.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(TrailingSwitchStyle())
            .card(padding: 14)
        }
    }

    private func addRule() {
        model.settings.rules.append(AutoRule(profileID: model.settings.currentProfileID))
    }

    private func status(_ title: String, _ value: String, _ symbol: String) -> some View {
        HStack(spacing: 9) {
            IconTile(symbol: symbol, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.callout.weight(.medium))
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                            .font(Theme.status)
                            .foregroundStyle(Theme.allowed)
                    }
                    DeleteButton(label: "Elimina regola", question: "Eliminare questa regola?",
                                 message: "DataLeash non si accenderà più da sola in questo caso.", action: onDelete)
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
                    if rule.ssidList.isEmpty {
                        Label("Aggiungi almeno una rete: senza nome la regola non può scattare.", systemImage: "exclamationmark.circle.fill")
                            .font(Theme.status)
                            .foregroundStyle(Theme.warning)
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
        }
    }
}
