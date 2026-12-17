import SwiftUI

enum Theme {
    /// Colore del marchio DataLeash (arancio corallo).
    static let brand = Color(red: 0.96, green: 0.45, blue: 0.22)
    static let allowed = Color(red: 0.20, green: 0.68, blue: 0.42)
    static let blocked = Color(red: 0.88, green: 0.28, blue: 0.30)
    static let download = Color(red: 0.24, green: 0.52, blue: 0.95)
    static let upload = Color(red: 0.62, green: 0.38, blue: 0.92)
    static let inactive = Color.secondary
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
                    .fill(active ? Theme.brand : Color.secondary.opacity(0.18))
                Image(systemName: "power")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(active ? Color.white : Color.secondary)
            }
            .frame(width: size, height: size)
            .shadow(color: active ? Theme.brand.opacity(0.45) : .clear, radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .help(active ? "Disattiva DataLeash" : "Attiva DataLeash")
        .animation(.easeInOut(duration: 0.15), value: active)
    }
}

/// Capsula con la regola di un'app.
/// DataLeash accesa: verde "Consentita" / rosso "Bloccata" (stato reale).
/// DataLeash spenta: grigio "Consentita" / "Da bloccare" (regola per quando si accende).
struct RuleBadge: View {
    @EnvironmentObject var model: AppModel
    let key: String

    var body: some View {
        let rule = model.rule(for: key)
        let enforced = model.isActive || model.limitBlocking
        let color = tint(rule, enforced: enforced)
        Button {
            if case .always = rule { return }
            model.setAllowed(key, !model.isAllowed(key))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol(rule))
                switch rule {
                case .temporary(let until):
                    Text(until, style: .timer).monospacedDigit()
                default:
                    Text(label(rule, enforced: enforced))
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(enforced ? 0.14 : 0.10)))
            .overlay(Capsule().stroke(color.opacity(enforced ? 0 : 0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help(rule, enforced: enforced))
    }

    private func label(_ rule: AppRule, enforced: Bool) -> String {
        switch rule {
        case .always: return "Sempre"
        case .allowed: return "Consentita"
        case .blocked: return enforced ? "Bloccata" : "Da bloccare"
        case .temporary: return ""
        }
    }

    private func symbol(_ rule: AppRule) -> String {
        switch rule {
        case .always: return "lock.fill"
        case .allowed: return "checkmark.circle.fill"
        case .blocked: return "xmark.circle.fill"
        case .temporary: return "clock.fill"
        }
    }

    private func tint(_ rule: AppRule, enforced: Bool) -> Color {
        switch rule {
        case .always: return .secondary
        case .temporary: return .orange
        case .allowed: return enforced ? Theme.allowed : Theme.allowed.opacity(0.8)
        case .blocked: return enforced ? Theme.blocked : .secondary
        }
    }

    private func help(_ rule: AppRule, enforced: Bool) -> String {
        if case .always = rule { return "Sempre consentita: serve al funzionamento della rete o di DataLeash." }
        if model.limitBlocking { return "Limite superato: tutte le app sono bloccate." }
        return enforced
            ? "Clic per cambiare la regola."
            : "DataLeash è spenta: ora tutto è consentito. Questa regola vale quando la accendi."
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
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.06)))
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
                Text(subtitle).foregroundStyle(.secondary)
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
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title).font(.callout.weight(.semibold))
                    if !compact {
                        Text(info.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let button = info.button {
                    Button(button) { info.action() }
                        .controlSize(compact ? .small : .regular)
                }
            }
            .padding(compact ? 8 : 12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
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
