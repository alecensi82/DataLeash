import SwiftUI

/// Colori e misure dell'interfaccia. Verde = può usare la rete, rosso = bloccata,
/// arancio = attenzione, blu = marchio e azioni.
enum Theme {
    static let brand = dynamic(light: (0.13, 0.36, 0.78), dark: (0.42, 0.65, 1.0))
    /// Fondo dei pulsanti principali, con testo bianco sopra.
    static let brandFill = dynamic(light: (0.13, 0.36, 0.78), dark: (0.20, 0.44, 0.88))
    static let allowed = dynamic(light: (0.05, 0.44, 0.25), dark: (0.28, 0.80, 0.50))
    /// Fondi e simboli (interruttori, pallini, avvisi): più vivaci dei testi, che devono restare leggibili.
    static let allowedFill = dynamic(light: (0.10, 0.56, 0.33), dark: (0.28, 0.80, 0.50))
    static let warningFill = dynamic(light: (0.76, 0.43, 0.02), dark: (1.0, 0.72, 0.28))
    static let blocked = dynamic(light: (0.74, 0.16, 0.16), dark: (1.0, 0.45, 0.42))
    static let warning = dynamic(light: (0.60, 0.32, 0.0), dark: (1.0, 0.72, 0.28))
    static let download = dynamic(light: (0.08, 0.38, 0.77), dark: (0.40, 0.68, 1.0))
    static let upload = dynamic(light: (0.50, 0.30, 0.80), dark: (0.74, 0.60, 1.0))

    static let media = dynamic(light: (0.80, 0.36, 0.10), dark: (1.0, 0.62, 0.38))

    static let canvas = dynamic(light: (0.957, 0.961, 0.969), dark: (0.115, 0.12, 0.135))
    static let card = dynamic(light: (1, 1, 1), dark: (0.165, 0.172, 0.19))
    static let hairline = Color.primary.opacity(0.09)
    static let radius: CGFloat = 14
    /// Testi di stato colorati: il più piccolo ancora comodo da leggere.
    static let status = Font.system(size: 11)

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

/// Contenuto di una sezione: scorre dentro la finestra e non si allarga all'infinito.
struct Page<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing, content: content)
                .frame(maxWidth: 1120, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Icona su un quadrato arrotondato colorato.
struct IconTile: View {
    let symbol: String
    var tint: Color = Theme.brand
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(tint.opacity(0.14)))
            .accessibilityHidden(true)
    }
}

/// Campo di ricerca con lente e pulsante per svuotarlo.
struct SearchField: View {
    var prompt = "Cerca"
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Svuota la ricerca")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().strokeBorder(Theme.hairline))
    }
}

/// Filtro a pillola con conteggio.
struct Chip: View {
    let title: String
    var count: Int?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                if let count { Text("\(count)").monospacedDigit().opacity(0.7) }
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(selected ? Theme.brandFill : Theme.card))
            .overlay(Capsule().strokeBorder(selected ? .clear : Theme.hairline))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Menu «…» di una riga: l'icona è piccola, l'area cliccabile no.
struct MoreMenu<Content: View>: View {
    let label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        Menu(content: content) {
            Image(systemName: "ellipsis")
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(label)
    }
}

/// Cestino di una scheda: chiede sempre conferma.
struct DeleteButton: View {
    let label: String
    let question: String
    let message: String
    let action: () -> Void
    @State private var confirm = false

    var body: some View {
        Button { confirm = true } label: {
            Image(systemName: "trash")
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .confirmationDialog(question, isPresented: $confirm) {
            Button("Elimina", role: .destructive, action: action)
        } message: {
            Text(message)
        }
    }
}

/// Elementi in fila che vanno a capo quando la riga è piena.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        return subviews.map { v in
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            defer { x += s.width + spacing; row = max(row, s.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: s)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let f = frames(proposal.width ?? .infinity, subviews)
        return CGSize(width: f.map(\.maxX).max() ?? 0, height: f.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, f) in zip(subviews, frames(bounds.width, subviews)) {
            v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }
}

/// Sezione ancora vuota: spiega a cosa serve e propone il primo passo.
struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 12) {
            IconTile(symbol: symbol, size: 56)
            Text(title).font(.title3.weight(.semibold))
            Text(detail)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 460)
            actions().padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .card()
    }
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

/// Quantità scritte a mano, lette allo stesso modo in tutti i campi.
enum Amount {
    static let maximum = 1_000_000.0
    static let tooBig = "Numero troppo grande."

    /// Legge i numeri all'italiana: la virgola separa i decimali e «1.000» vale mille. «1.5» resta uno e mezzo.
    static func parse(_ text: String) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.contains(",") || t.range(of: #"^\d{1,3}(\.\d{3})+$"#, options: .regularExpression) != nil {
            t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        }
        return t.range(of: #"^\d*\.?\d*$"#, options: .regularExpression) != nil ? Double(t) : nil
    }

    /// Come `parse` lo rilegge: virgola per i decimali, senza zeri inutili.
    static func text(_ value: Double) -> String {
        var t = String(format: "%.3f", value).replacingOccurrences(of: ".", with: ",")
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(",") { t.removeLast() }
        return t
    }

    /// Campo GB di un piano dati: vuoto o zero significa nessun limite.
    static func plan(_ text: String) -> (bytes: Int64?, problem: String?) {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return (0, nil) }
        guard let gb = parse(text) else { return (nil, "Scrivi un numero, per esempio 50 o 1,5. Vuoto: nessun limite.") }
        return gb <= maximum ? (Int64(gb * 1_000_000_000), nil) : (nil, tooBig)
    }

    static func planText(_ bytes: Int64) -> String { bytes > 0 ? text(bytes.gigabytes) : "" }
}

/// Errore sotto un campo, con il valore che resta in uso.
struct FieldProblem: View {
    let text: String
    let kept: Int64

    var body: some View {
        Label(text + (kept > 0 ? " Resta valido \(Bytes.format(kept))." : ""), systemImage: "exclamationmark.circle.fill")
            .font(Theme.status)
            .foregroundStyle(Theme.blocked)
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

    /// Forma breve per le colonne strette: "5 min fa", "14:32", "18 dic".
    static func short(_ date: Date) -> String {
        let s = Date().timeIntervalSince(date)
        if s < 60 { return "adesso" }
        if s < 3600 { return "\(Int(s / 60)) min fa" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "d MMM"
        return f.string(from: date)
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
                    .fill(active ? Theme.allowedFill : Color.primary.opacity(0.08))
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

/// Testo a sinistra e interruttore a destra, come nelle Impostazioni di Sistema.
struct TrailingSwitchStyle: ToggleStyle {
    var tint: Color = Theme.brandFill

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 0)
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(SolidSwitchStyle(tint: tint))
                .labelsHidden()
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
                    .toggleStyle(SolidSwitchStyle(tint: isTemporary(rule) ? Theme.warningFill : Theme.allowedFill))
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
        let state = rule == .blocked ? "Non consentita" : "Consentita"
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
            // Rosso solo se l'app è stata fermata davvero da poco; altrimenti è soltanto la regola.
            if let d = app.lastBlocked, Date().timeIntervalSince(d) < 3600 {
                Text("Bloccata \(When.short(d))").foregroundStyle(Theme.blocked)
            } else {
                Text("Non consentita").foregroundStyle(.secondary)
            }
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
                IconTile(symbol: symbol, tint: tint, size: 24)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.callout.weight(.medium))
            .lineLimit(1)
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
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

/// Schede affiancate, tutte alte uguali; se la finestra è stretta vanno a due per riga.
struct AdaptiveCards: Layout {
    var spacing: CGFloat = 12
    var minWidth: CGFloat = 165

    private func columns(_ width: CGFloat, _ n: Int) -> Int {
        n > 2 && (width - spacing * CGFloat(n - 1)) / CGFloat(n) < minWidth ? 2 : max(n, 1)
    }

    private func heights(_ width: CGFloat, _ subviews: Subviews) -> (cell: CGFloat, columns: Int, rows: [CGFloat]) {
        let c = columns(width, subviews.count), cell = (width - spacing * CGFloat(c - 1)) / CGFloat(c)
        let rows = stride(from: 0, to: subviews.count, by: c).map { i in
            subviews[i..<min(i + c, subviews.count)].map { $0.sizeThatFits(.init(width: cell, height: nil)).height }.max() ?? 0
        }
        return (cell, c, rows)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 700
        let rows = heights(width, subviews).rows
        return CGSize(width: width, height: rows.reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let h = heights(bounds.width, subviews)
        var y = bounds.minY
        for (r, height) in h.rows.enumerated() {
            for c in 0..<h.columns where r * h.columns + c < subviews.count {
                subviews[r * h.columns + c].place(at: CGPoint(x: bounds.minX + CGFloat(c) * (h.cell + spacing), y: y),
                                                  proposal: .init(width: h.cell, height: height))
            }
            y += height + spacing
        }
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

/// Riga introduttiva della sezione: il titolo è già nella barra della finestra.
struct SectionIntro: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Avviso mostrato quando il filtro non è pronto.
struct HealthBanner: View {
    @EnvironmentObject var model: AppModel
    var compact = false

    var body: some View {
        if let info = info {
            Notice(symbol: "exclamationmark.triangle.fill", tint: Theme.warningFill,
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
        case .notFiltering:
            return ("Il filtro non è in funzione", "Le app non sono bloccate e i consumi non vengono contati. DataLeash sta provando a riavviarlo.",
                    "Riprova", { model.extensionManager.restartFilter(force: true) })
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

/// Con zero app consentite accendere DataLeash ferma tutta la rete: va detto prima.
struct NoAppsNotice: View {
    @EnvironmentObject var model: AppModel
    var compact = false
    let choose: () -> Void

    var body: some View {
        if model.allowedCount == 0 {
            Notice(symbol: "exclamationmark.circle.fill", tint: Theme.warningFill,
                   title: compact ? "0 app consentite" : "«\(model.currentProfile?.name ?? "")»: 0 app consentite",
                   detail: model.isActive ? "Tutte le app sono bloccate." : compact ? "Se accendi, blocchi tutto." : "Se accendi DataLeash, blocca tutte le app.") {
                Button("Scegli le app", action: choose)
            }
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
