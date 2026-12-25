import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ti diamo il benvenuto in DataLeash").font(.title2.weight(.semibold))
                    Text("Tieni al guinzaglio i dati quando sei in hotspot: solo le app che scegli possono usare la rete.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            step(1, "Installa il filtro di rete",
                 "DataLeash usa un'estensione di sistema per vedere quali app si connettono.",
                 done: model.extensionManager.status == .active || model.extensionManager.status == .waitingApproval) {
                Button(model.extensionManager.status == .activating ? "Installazione…" : "Installa") {
                    model.extensionManager.install()
                }
                .disabled(model.extensionManager.status == .activating)
                .modifier(Highlight(on: current == 1))
            }

            step(2, "Consenti l'estensione",
                 "Impostazioni di Sistema › Generali › Elementi login ed estensioni › Estensioni di rete: attiva DataLeash.",
                 done: model.extensionManager.status == .active) {
                Button("Apri Impostazioni") { SystemSettings.openNetworkExtensions() }
                    .modifier(Highlight(on: current == 2))
            }

            step(3, "Consenti il filtro dei contenuti",
                 "macOS chiederà se DataLeash può «filtrare i contenuti di rete»: scegli Consenti.",
                 done: model.extensionManager.filterEnabled) {
                Button("Abilita filtro") { model.extensionManager.setFilterEnabled(true) }
                    .disabled(model.extensionManager.status != .active)
                    .modifier(Highlight(on: current == 3))
            }

            step(4, "Verifica la connessione",
                 "Quando tutto è pronto DataLeash riceve i consumi dal filtro ogni 2 secondi.",
                 done: model.filterConnected) {
                EmptyView()
            }

            Text("Stato estensione: \(model.extensionManager.status.label)")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Toggle("Avvia al login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                Spacer()
                Button("Più tardi") { model.showWelcome = false }
                Button("Fine") { model.completeOnboarding() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(current != nil)
                    .help(current == nil ? "" : "Disponibile quando tutti i passi sono completati")
            }
        }
        .padding(28)
        .frame(width: 560)
    }

    /// Primo passo ancora da fare; nil quando è tutto pronto.
    private var current: Int? {
        switch model.extensionManager.status {
        case .active: break
        case .waitingApproval: return 2
        default: return 1
        }
        if !model.extensionManager.filterEnabled { return 3 }
        return model.filterConnected ? nil : 4
    }

    /// Mette in evidenza il pulsante del passo corrente.
    private struct Highlight: ViewModifier {
        let on: Bool
        @ViewBuilder func body(content: Content) -> some View {
            if on { content.buttonStyle(.borderedProminent) } else { content }
        }
    }

    private func step<Content: View>(_ n: Int, _ title: String, _ detail: String, done: Bool,
                                     @ViewBuilder action: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(done ? Theme.allowedFill : Theme.brand.opacity(0.15))
                if done {
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                } else {
                    Text("\(n)").font(.caption.bold()).foregroundStyle(Theme.brand)
                }
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            action()
        }
    }
}
