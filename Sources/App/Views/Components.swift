import SwiftUI

/// Colori e misure dell'interfaccia. Verde = può usare la rete, rosso = bloccata,
/// arancio = attenzione, blu = marchio e azioni.
enum Theme {
    static let brand = dynamic(light: (0.13, 0.36, 0.78), dark: (0.42, 0.65, 1.0))
    /// Fondo dei pulsanti principali, con testo bianco sopra.
    static let brandFill = dynamic(light: (0.13, 0.36, 0.78), dark: (0.20, 0.44, 0.88))
    static let allowed = dynamic(light: (0.10, 0.56, 0.33), dark: (0.28, 0.80, 0.50))
    static let blocked = dynamic(light: (0.80, 0.20, 0.20), dark: (1.0, 0.45, 0.42))
    static let warning = dynamic(light: (0.76, 0.43, 0.02), dark: (1.0, 0.72, 0.28))
    static let download = dynamic(light: (0.13, 0.45, 0.86), dark: (0.40, 0.68, 1.0))
    static let upload = dynamic(light: (0.50, 0.30, 0.80), dark: (0.74, 0.60, 1.0))

    static let canvas = dynamic(light: (0.957, 0.961, 0.969), dark: (0.115, 0.12, 0.135))
    static let card = dynamic(light: (1, 1, 1), dark: (0.165, 0.172, 0.19))
    static let hairline = Color.primary.opacity(0.09)
    static let radius: CGFloat = 10

    private static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

/// Riquadro standard: usato da schede e GroupBox.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.hairline))
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { self.padding(padding).modifier(CardBackground()) }
}

struct CardGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            configuration.label.font(.headline).labelStyle(.titleOnly)
            configuration.content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Riga d'avviso con testo e un'eventuale azione.
struct Notice<Actions: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    var detail: String?
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            actions()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(tint.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(tint.opacity(0.25)))
    }
}

enum When {
    /// "adesso", "5 minuti fa", "ieri": senza secondi che scorrono.
    static func ago(_ date: Date) -> String {
        if Date().timeIntervalSince(date) < 60 { return "adesso" }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateTimeStyle = .named
        return f.localizedString(for: date, relativeTo: Date())
    }
}

struct AppIconView: View {
    let key: String
    var size: CGFloat = 20

    var body: some View {
        Image(nsImage: AppCatalog.shared.icon(for: key))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// Grande interruttore circolare dell'app.
struct PowerButton: View {
    let active: Bool
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(active ? Theme.allowed : Color.primary.opacity(0.08))
                Image(systemName: "power")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(active ? Color.white : Color.primary.opacity(0.65))
            }
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(active ? .clear : Theme.hairline))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(active ? "Spegni DataLeash" : "Accendi DataLeash")
        .accessibilityLabel(active ? "Spegni DataLeash" : "Accendi DataLeash")
        .animation(.easeInOut(duration: 0.15), value: active)
    }
}

/// Interruttore che resta colorato anche quando la finestra non è in primo piano
/// (quello di sistema diventa grigio e acceso e spento si confondono).
struct SolidSwitchStyle: ToggleStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? tint : Color.primary.opacity(0.16))
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5).padding(2)
                }
                .frame(width: 30, height: 17)
                .contentShape(Capsule())
                .animation(.easeOut(duration: 0.15), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

/// Interruttore di un'app: acceso = può usare la rete quando DataLeash è accesa.
/// Larghezza fissa, così le righe restano allineate.
struct RuleSwitch: View {
    @EnvironmentObject var model: AppModel
    let key: String
    let name: String

    var body: some View {
        let rule = model.rule(for: key)
        Group {
            if rule == .always {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .help("Sempre consentita: serve al funzionamento della rete o di DataLeash.")
                    .accessibilityLabel("\(name): sempre consentita")
            } else {
                Toggle("Consenti a \(name) di usare la rete", isOn: Binding(
                    get: { rule != .blocked },
                    set: { model.setAllowed(key, $0) }))
                    .toggleStyle(SolidSwitchStyle(tint: isTemporary(rule) ? Theme.warning : Theme.allowed))
                    .help(help(rule))
            }
        }
        .frame(width: 34)
    }

    private func isTemporary(_ rule: AppRule) -> Bool {
        if case .temporary = rule { return true }
        return false
    }

    private func help(_ rule: AppRule) -> String {
        if model.limitBlocking { return "Limite superato: tutte le app sono bloccate." }
        let state = rule == .blocked ? "Bloccata" : "Consentita"
        return model.isActive ? state : "\(state) quando DataLeash è accesa. Adesso è spenta e nessuna app è bloccata."
    }
}

/// Stato di un'app in parole, mostrato solo quando c'è qualcosa da dire.
struct AppStatusText: View {
    @EnvironmentObject var model: AppModel
    let app: KnownApp

    var body: some View {
        let rule = model.rule(for: app.key)
        if case .temporary(let until) = rule {
            Text("Consentita ancora per \(until, style: .timer)").foregroundStyle(Theme.warning)
        } else if model.limitBlocking && rule != .always {
            Text("Bloccata: limite raggiunto").foregroundStyle(Theme.blocked)
        } else if model.isActive && rule == .blocked {
            Text(app.lastBlocked.map { "Bloccata \(When.ago($0))" } ?? "Bloccata").foregroundStyle(Theme.blocked)
        } else if let rate = model.appRates[app.key], rate >= 1_000 {
            Text("In uso · \(Bytes.rate(rate))").foregroundStyle(Theme.download)
        }
    }
}

/// Velocità attuale, scaricata e inviata.
struct LiveRates: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Label(Bytes.rate(model.rateIn), systemImage: "arrow.down")
                .foregroundStyle(model.rateIn > 0 ? Theme.download : .secondary)
            Label(Bytes.rate(model.rateOut), systemImage: "arrow.up")
                .foregroundStyle(model.rateOut > 0 ? Theme.upload : .secondary)
        }
        .labelStyle(TightLabelStyle())
        .monospacedDigit()
        .fixedSize()
    }
}

struct StatCard: View {
    let title: String
    let value: String
    var subtitle: String?
    var symbol: String
    var tint: Color = Theme.brand
    var progress: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(tint)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.callout.weight(.medium))
            .lineLimit(1)
            Text(value)
                .font(.system(size: 21, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let progress {
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(progress >= 1 ? Theme.blocked : tint)
            }
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(padding: 14)
    }
}

struct InOutLabel: View {
    let counter: ByteCounter
    var font: Font = .caption

    var body: some View {
        HStack(spacing: 8) {
            Label(Bytes.short(counter.bytesIn), systemImage: "arrow.down")
                .foregroundStyle(Theme.download)
            Label(Bytes.short(counter.bytesOut), systemImage: "arrow.up")
                .foregroundStyle(Theme.upload)
        }
        .labelStyle(TightLabelStyle())
        .font(font)
        .monospacedDigit()
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
            configuration.title
        }
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title2.bold())
            if let subtitle {
                Text(subtitle)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Avviso mostrato quando il filtro non è pronto.
struct HealthBanner: View {
    @EnvironmentObject var model: AppModel
    var compact = false

    var body: some View {
        if let info = info {
            Notice(symbol: "exclamationmark.triangle.fill", tint: Theme.warning,
                   title: info.title, detail: compact ? nil : info.detail) {
                if let button = info.button {
                    Button(button) { info.action() }
                        .controlSize(compact ? .small : .regular)
                }
            }
        }
    }

    private var info: (title: String, detail: String, button: String?, action: () -> Void)? {
        switch model.health {
        case .ok:
            if model.limitBlocking {
                return ("Limite raggiunto: rete bloccata", "Tutte le app sono bloccate finché non cambia il periodo o sblocchi il limite.",
                        "Sblocca fino a domani", { model.overrideLimitsUntilTomorrow() })
            }
            return nil
        case .needsInstall:
            return ("Filtro di rete non installato", "Serve per bloccare le app e contare i dati.",
                    "Installa", { model.extensionManager.install() })
        case .needsApproval:
            return ("Approva l'estensione", "Impostazioni di Sistema › Generali › Elementi login ed estensioni › Estensioni di rete.",
                    "Apri Impostazioni", { SystemSettings.openNetworkExtensions() })
        case .filterOff:
            return ("Il filtro è disattivato", "Riattivalo per bloccare e contare.",
                    "Attiva filtro", { model.extensionManager.setFilterEnabled(true) })
        case .notConnected:
            if let since = model.disconnectedSince, Date().timeIntervalSince(since) > 180 {
                return ("Il filtro funziona, ma l'app non riesce a collegarsi",
                        "Capita a volte dopo un aggiornamento. I consumi restano salvati nel filtro e verranno recuperati: se non si risolve, riavvia il Mac.",
                        "Riprova", {
                            model.extensionManager.restartFilter(force: true)
                        })
            }
            return ("Connessione al filtro in corso…", "Di solito si risolve da sola in pochi secondi.",
                    nil, {})
        }
    }
}

enum SystemSettings {
    static func openNetworkExtensions() {
        let urls = [
            "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.system_extension.network_extension.extension-point",
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
        ]
        for s in urls {
            if let url = URL(string: s), NSWorkspace.shared.open(url) { return }
        }
    }

    static func openNotifications() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openLocalNetwork() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openNetwork() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

extension Int64 {
    /// Gigabyte (base 1000) come Double, per i campi di testo.
    var gigabytes: Double {
        get { Double(self) / 1_000_000_000 }
    }
}
