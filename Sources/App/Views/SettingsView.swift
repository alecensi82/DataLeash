import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var planText = ""
    @State private var planProblem: String?
    @FocusState private var editingPlan: Bool
    @State private var confirmReset = false
    @State private var confirmUninstall = false

    var body: some View {
        form
    }

    private var form: some View {
        Form {
            Section("Generale") {
                Toggle("Avvia DataLeash al login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }))
                Toggle(isOn: $model.settings.showInDock) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mostra DataLeash nel Dock")
                        Text("L'icona nella barra dei menu resta sempre disponibile.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Notifica quando un'app viene bloccata", isOn: $model.settings.notifyBlocked)
                Picker("Consumo nella barra dei menu", selection: $model.settings.menuBarMetric) {
                    ForEach(MenuBarMetric.allCases) { Text($0.label).tag($0) }
                }
                Toggle(isOn: $model.settings.operatorLookup) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Riconosci l'operatore di rete")
                        Text("A ogni cambio di rete chiede a ifconfig.co (o ipinfo.io) a quale operatore appartiene il tuo IP pubblico.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Button("Impostazioni notifiche di macOS…") { SystemSettings.openNotifications() }
                    .buttonStyle(.link)
            }

            Section("Piano dati") {
                Toggle("Imposta un limite di dati", isOn: $model.settings.planEnabled)
                if model.settings.planEnabled {
                    HStack {
                        TextField("Limite", text: $planText, prompt: Text("es. 50"))
                            .focused($editingPlan)
                            .onSubmit(applyPlan)
                        Text("GB").foregroundStyle(.secondary)
                    }
                    if let planProblem { FieldProblem(text: planProblem, kept: model.settings.planBytes) }
                    Picker("Si rinnova il giorno", selection: $model.settings.renewalDay) {
                        ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                    }
                }
                Text(model.settings.planEnabled
                     ? "Periodo attuale: \(dateString(model.billingPeriodStart())) – \(dateString(model.billingPeriodEnd()))"
                     : "Nessun limite: i consumi sono conteggiati per mese di calendario. Ogni operatore può avere il suo limite nella sezione Operatori.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Aggiornamenti") {
                UpdateSection(updater: model.updater)
            }

            Section("Filtro di rete") {
                LabeledContent("Estensione", value: model.extensionManager.status.label)
                LabeledContent("Filtro", value: model.extensionManager.filterEnabled ? "Abilitato" : "Disabilitato")
                LabeledContent("Connessione", value: model.filterConnected ? "Connessa\(model.filterVersion.map { " · v\($0)" } ?? "")" : "Non connessa")
                Toggle(isOn: $model.settings.deepInspection) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ispezione completa")
                        Text("Conta ogni byte e chiude anche le connessioni già aperte quando blocchi un'app. Usa un po' più di CPU.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button(model.extensionManager.status == .active ? "Reinstalla estensione" : "Installa estensione") {
                        model.extensionManager.install()
                    }
                    Button("Approva in Impostazioni di Sistema…") { SystemSettings.openNetworkExtensions() }
                    Spacer()
                    Button("Disinstalla…", role: .destructive) { confirmUninstall = true }
                }
                if let error = model.extensionManager.lastError {
                    Text(error).font(.caption).foregroundStyle(Theme.blocked)
                }
            }

            Section("Dati") {
                HStack {
                    Button("Esporta consumi in CSV…") { model.exportCSV() }
                    Button("Mostra cartella dati") {
                        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                            .appendingPathComponent("DataLeash")
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    Spacer()
                    Button("Azzera statistiche…", role: .destructive) { confirmReset = true }
                }
                Button("Mostra di nuovo il benvenuto") { model.showWelcome = true }
                    .buttonStyle(.link)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear {
            planText = Amount.planText(model.settings.planBytes)
            model.launchAtLogin = LoginItem.isEnabled
        }
        .onChange(of: planText) { _ in applyPlan() }
        .onChange(of: editingPlan) { on in
            if !on && planProblem != nil { planText = Amount.planText(model.settings.planBytes) }
        }
        .confirmationDialog("Azzerare tutte le statistiche?", isPresented: $confirmReset) {
            Button("Azzera", role: .destructive) { model.resetStatistics() }
        } message: {
            Text("I consumi registrati verranno cancellati. Profili e regole restano.")
        }
        .confirmationDialog("Disinstallare il filtro di rete?", isPresented: $confirmUninstall) {
            Button("Disinstalla", role: .destructive) { model.extensionManager.uninstall() }
        } message: {
            Text("DataLeash non potrà più bloccare né contare finché non lo reinstalli.")
        }
    }

    private func applyPlan() {
        let r = Amount.plan(planText)
        planProblem = r.problem
        if let bytes = r.bytes, bytes != model.settings.planBytes { model.settings.planBytes = bytes }
    }

    private func dateString(_ d: Date) -> String {
        DateFormatter.localizedString(from: d, dateStyle: .medium, timeStyle: .none)
    }
}
