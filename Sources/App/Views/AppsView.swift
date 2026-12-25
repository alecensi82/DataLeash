import SwiftUI

struct AppsView: View {
    @EnvironmentObject var model: AppModel
    @State private var search = ""
    @State private var filter: Filter = .all
    @State private var sortOrder = [KeyPathComparator(\Row.today, order: .reverse), KeyPathComparator(\Row.month, order: .reverse)]

    enum Filter: String, CaseIterable, Identifiable {
        case all, allowed, blocked
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: return "Tutte"
            case .allowed: return "Consentite"
            case .blocked: return "Non consentite"
            }
        }
    }

    struct Row: Identifiable {
        let app: KnownApp
        let today: Int64
        let month: Int64
        let blocked: Date
        var id: String { app.key }
        var name: String { app.name }
    }

    private var rows: [Row] {
        let today = model.todayTotals
        let month = model.totals(for: .month30)
        return model.sortedApps()
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.key.localizedCaseInsensitiveContains(search) }
            .filter { app in
                switch filter {
                case .all: return true
                case .allowed: return model.rule(for: app.key) != .blocked
                case .blocked: return model.rule(for: app.key) == .blocked
                }
            }
            .map { Row(app: $0, today: today[$0.key]?.total ?? 0, month: month[$0.key]?.total ?? 0, blocked: $0.lastBlocked ?? .distantPast) }
            .sorted(using: sortOrder)
    }

    var body: some View {
        let rows = rows
        VStack(alignment: .leading, spacing: 16) {
            SectionIntro("Quando DataLeash è accesa, usano la rete solo le app consentite nel profilo «\(model.currentProfile?.name ?? "")».")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    filters
                    Spacer(minLength: 0)
                    SearchField(prompt: "Cerca app", text: $search).frame(width: 200)
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) { filters }
                    SearchField(prompt: "Cerca app", text: $search)
                }
            }
            // Le celle ricevono il modello in modo esplicito: passando da una sezione all'altra la
            // tabella può crearle prima di ereditarlo, e l'app si chiuderebbe.
            // Altezza lasciata alla finestra: l'elenco scorre al suo interno.
            Table(rows, sortOrder: $sortOrder) {
                TableColumn("App", value: \.name) { row in
                    HStack(spacing: 10) {
                        AppIconView(key: row.app.key, size: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(row.app.name).lineLimit(1)
                            AppStatusText(app: row.app).font(Theme.status).monospacedDigit().lineLimit(1)
                        }
                    }
                    .frame(height: 38)
                    .help(AppCatalog.shared.path(for: row.app.key) ?? row.app.key)
                    .environmentObject(model)
                }
                .width(min: 150, ideal: 200)
                TableColumn("Oggi", value: \.today) { row in amount(row.today) }
                    .width(min: 60, ideal: 72)
                TableColumn("30 giorni", value: \.month) { row in amount(row.month) }
                    .width(min: 66, ideal: 76)
                TableColumn("Ultimo blocco", value: \.blocked) { row in
                    Text(row.app.lastBlocked.map(When.short) ?? "—").foregroundStyle(.secondary).lineLimit(1)
                        .help(row.app.lastBlocked.map { DateFormatter.localizedString(from: $0, dateStyle: .long, timeStyle: .short) } ?? "")
                }
                .width(min: 80, ideal: 100)
                TableColumn("Consenti") { row in
                    HStack(spacing: 6) {
                        RuleSwitch(key: row.app.key, name: row.app.name)
                        MoreMenu(label: "Altre opzioni per \(row.app.name)") {
                            TemporaryAllowMenu(key: row.app.key)
                            Divider()
                            Button("Rimuovi dall'elenco") { model.forgetApp(row.app.key) }
                        }
                    }
                    .environmentObject(model)
                }
                .width(74)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.hairline))
            .overlay {
                if rows.isEmpty {
                    Text(model.knownApps.isEmpty ? "Le app compariranno qui appena usano la rete." : "Nessuna app corrisponde.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 20)
    }

    @ViewBuilder private var filters: some View {
        Picker("Mostra", selection: $filter) {
            ForEach(Filter.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        Toggle("Servizi di sistema", isOn: $model.settings.showSystemProcesses)
            .toggleStyle(.checkbox)
            .fixedSize()
    }

    private func amount(_ v: Int64) -> some View {
        Text(v > 0 ? Bytes.short(v) : "—")
            .monospacedDigit()
            .foregroundStyle(v > 0 ? .primary : .tertiary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
