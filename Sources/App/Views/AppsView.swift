import SwiftUI

struct AppsView: View {
    @EnvironmentObject var model: AppModel
    @State private var search = ""
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all, allowed, blocked
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: return "Tutte"
            case .allowed: return "Consentite"
            case .blocked: return "Bloccate"
            }
        }
    }

    private var apps: [KnownApp] {
        model.sortedApps()
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.key.localizedCaseInsensitiveContains(search) }
            .filter { app in
                switch filter {
                case .all: return true
                case .allowed: return model.isAllowed(app.key)
                case .blocked: return !model.isAllowed(app.key)
                }
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "App",
                              subtitle: "Con DataLeash attiva, solo le app consentite nel profilo «\(model.currentProfile?.name ?? "")» possono usare la rete. Gli helper sono raggruppati con la loro app.")
                HStack {
                    Picker("", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 280)
                    Toggle("Processi di sistema", isOn: $model.settings.showSystemProcesses)
                        .toggleStyle(.checkbox)
                    Spacer()
                    TextField("Cerca", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                }
            }
            .padding([.horizontal, .top], 24)
            .padding(.bottom, 12)

            HStack {
                Text("App").frame(maxWidth: .infinity, alignment: .leading)
                Text("Oggi").frame(width: 80, alignment: .trailing)
                Text("30 giorni").frame(width: 80, alignment: .trailing)
                Text("Ultimo blocco").frame(width: 110, alignment: .trailing)
                Text("Stato").frame(width: 130, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 34)
            .padding(.bottom, 4)

            List {
                ForEach(apps) { app in
                    AppTableRow(app: app)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .overlay {
                if apps.isEmpty {
                    Text(model.knownApps.isEmpty ? "Le app compariranno qui appena usano la rete." : "Nessuna app corrisponde.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct AppTableRow: View {
    @EnvironmentObject var model: AppModel
    let app: KnownApp

    var body: some View {
        HStack {
            HStack(spacing: 10) {
                AppIconView(key: app.key, size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name).lineLimit(1)
                    Text(app.key)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Bytes.short(model.todayTotals[app.key]?.total ?? 0))
                .frame(width: 80, alignment: .trailing)
            Text(Bytes.short(model.totals(for: .month30)[app.key]?.total ?? 0))
                .frame(width: 80, alignment: .trailing)
            Group {
                if let d = app.lastBlocked {
                    Text(d, style: .relative)
                } else {
                    Text("—")
                }
            }
            .frame(width: 110, alignment: .trailing)
            .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                RuleBadge(key: app.key)
                Menu {
                    TemporaryAllowMenu(key: app.key)
                    Divider()
                    Button("Dimentica questa app") { model.forgetApp(app.key) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .frame(width: 130, alignment: .trailing)
        }
        .font(.callout)
        .monospacedDigit()
        .padding(.vertical, 2)
        .contextMenu { TemporaryAllowMenu(key: app.key) }
    }
}
