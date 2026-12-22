import SwiftUI

/// Pannello che si apre dalla barra dei menu.
struct MenuBarView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var search = ""
    @State private var showServices = false

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.health != .ok || model.limitBlocking {
                HealthBanner(compact: true)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
            }
            usage
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            Divider()
            listHeader
            appList
            Divider()
            footer
            Divider()
            about
        }
        .frame(width: 380)
        .background(Theme.canvas)
    }

    // MARK: - Intestazione

    private var header: some View {
        HStack(spacing: 12) {
            PowerButton(active: model.isActive) { model.toggleActive() }
            VStack(alignment: .leading, spacing: 2) {
                Text(model.isActive ? "DataLeash è accesa" : "DataLeash è spenta")
                    .font(.headline)
                Text(model.isActive ? "Blocca le app non consentite" : "Nessuna app è bloccata")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 4)
            profileMenu
        }
        .padding(14)
    }

    private var profileMenu: some View {
        Menu {
            Section("Profilo") {
                ForEach(model.settings.profiles) { p in
                    Toggle(p.name, isOn: Binding(
                        get: { p.id == model.settings.currentProfileID },
                        set: { _ in model.selectProfile(p.id) }))
                }
            }
            Divider()
            Button("Modifica profili…") { open(.profiles) }
        } label: {
            Text(model.currentProfile?.name ?? "Profilo").lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .frame(maxWidth: 110)
        .fixedSize(horizontal: true, vertical: false)
        .help("Profilo in uso: decide quali app sono consentite")
    }

    // MARK: - Consumi

    private var usage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if model.isActive {
                    usageCell("Sessione", model.session.total.total)
                    Divider().frame(height: 32)
                }
                usageCell("Oggi", model.todayTotal.total)
                Divider().frame(height: 32)
                usageCell(model.settings.planEnabled ? "Piano dati" : "Questo mese", model.planTotal.total,
                          limit: model.settings.limitBytes)
            }
            .padding(.vertical, 10)
            Divider()
            HStack(spacing: 6) {
                Image(systemName: model.currentOperator?.symbol ?? "network")
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(operatorLine).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                LiveRates()
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .help(networkHelp)
        }
        .modifier(CardBackground())
    }

    private func usageCell(_ title: String, _ value: Int64, limit: Int64 = 0) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Bytes.short(value))
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
            if limit > 0 {
                let p = Double(value) / Double(limit)
                ProgressView(value: min(p, 1))
                    .tint(p >= 1 ? Theme.blocked : p >= 0.8 ? Theme.warning : Theme.brand)
                Text("su \(Bytes.short(limit))").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
    }

    private var operatorLine: String {
        guard model.network.isConnected else { return "Nessuna connessione" }
        guard let op = model.currentOperator else { return model.network.interfaceLabel }
        if op.limitBytes > 0 {
            return "\(op.displayName) · \(Bytes.short(model.operatorPeriodTotal(op).total)) di \(Bytes.short(op.limitBytes))"
        }
        return op.displayName
    }

    private var networkHelp: String {
        var parts = [model.network.interfaceLabel]
        if let ssid = model.network.ssid { parts.append("«\(ssid)»") }
        if model.network.isExpensive { parts.append("rete a consumo") }
        if let op = model.currentOperator {
            parts.append("\(op.displayName): oggi \(Bytes.short(model.operatorTotal(op.id, period: .today).total))")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Elenco app

    private var listHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Cerca app", text: $search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Cancella ricerca")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
            HStack(spacing: 8) {
                Text(model.isActive ? "Consumi della sessione" : "Consumi di oggi")
                Spacer()
                Text("Consenti")
                    .padding(.trailing, 28)
                    .help("Quando DataLeash è accesa, solo queste app possono usare la rete.")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var appList: some View {
        let counters = model.isActive ? model.session.apps : model.todayTotals
        let all = model.sortedApps(includeSystem: true, recentDays: 30, by: counters)
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        let apps = all.filter { !AppCatalog.isService($0.key) }
        let services = all.filter { AppCatalog.isService($0.key) }
        let expanded = showServices || !search.isEmpty
        return Group {
            if all.isEmpty {
                Text(search.isEmpty ? "Le app compariranno qui appena usano la rete." : "Nessuna app trovata per «\(search)».")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(apps) { MenuAppRow(app: $0, bytes: counters[$0.key]?.total ?? 0) }
                        if !services.isEmpty {
                            servicesHeader(services, counters: counters, expanded: expanded)
                            if expanded {
                                ForEach(services) { MenuAppRow(app: $0, bytes: counters[$0.key]?.total ?? 0) }
                            }
                        }
                    }
                    .padding(.bottom, 6)
                }
                .frame(height: 330)
            }
        }
    }

    private func servicesHeader(_ services: [KnownApp], counters: [String: ByteCounter], expanded: Bool) -> some View {
        Button { showServices.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .frame(width: 24)
                Text("Servizi di sistema (\(services.count))")
                Spacer()
                Text(Bytes.short(services.reduce(Int64(0)) { $0 + (counters[$1.key]?.total ?? 0) }))
                    .monospacedDigit()
                    .padding(.trailing, 72)
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Divider().padding(.horizontal, 14) }
    }

    // MARK: - Piè di pagina

    private var footer: some View {
        HStack(spacing: 8) {
            Button { open(nil) } label: {
                Label("Apri DataLeash", systemImage: "macwindow")
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.brandFill))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Apri la finestra con statistiche, operatori, profili e impostazioni")
            Spacer()
            Button("Test velocità") { open(.speed) }
            Button("Esci") {
                model.saveNow()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
            }
        }
        .buttonStyle(.bordered)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// Versione, crediti e aggiornamenti.
    private var about: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(versionLine).lineLimit(1).help(versionHelp)
                Link("Creata da Alessandro Censi", destination: Updater.projectURL)
                    .foregroundStyle(.secondary)
                    .help("Apri la pagina di DataLeash su GitHub")
            }
            Spacer(minLength: 8)
            switch model.updater.state {
            case .available(let version):
                Button("Aggiorna a \(version)") { Task { await model.updater.install() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            case .checking, .installing:
                ProgressView().controlSize(.small)
            default:
                Button("Cerca aggiornamenti") { Task { await model.updater.check() } }
                    .buttonStyle(.plain)
                    .underline()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    private var versionLine: String {
        let name = "DataLeash \(model.updater.currentVersion)"
        switch model.updater.state {
        case .idle: return name
        case .checking: return "\(name) · controllo in corso…"
        case .upToDate: return "\(name) · è aggiornata"
        case .available: return "\(name) · nuova versione disponibile"
        case .installing: return "\(name) · installazione…"
        case .failed: return "\(name) · non riuscito, riprova"
        }
    }

    private var versionHelp: String {
        if case .failed(let message) = model.updater.state { return message }
        return ""
    }

    private func open(_ section: MainSection?) {
        if let section { model.requestedSection = section }
        model.openWindowAction = { openWindow(id: "main") }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct MenuAppRow: View {
    @EnvironmentObject var model: AppModel
    let app: KnownApp
    let bytes: Int64
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            AppIconView(key: app.key, size: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(app.name).lineLimit(1).truncationMode(.middle)
                AppStatusText(app: app)
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(bytes > 0 ? Bytes.short(bytes) : "—")
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize()
            RuleSwitch(key: app.key, name: app.name)
            Menu {
                TemporaryAllowMenu(key: app.key)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 22)
            .opacity(hovering ? 1 : 0.5)
            .accessibilityLabel("Altre opzioni per \(app.name)")
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(hovering ? Color.primary.opacity(0.05) : .clear)
        .onHover { hovering = $0 }
        .contextMenu { TemporaryAllowMenu(key: app.key) }
    }
}

/// Voci comuni per consentire/bloccare un'app.
struct TemporaryAllowMenu: View {
    @EnvironmentObject var model: AppModel
    let key: String

    var body: some View {
        Button("Consenti per 15 minuti") { model.allowTemporarily(key, minutes: 15) }
        Button("Consenti per 1 ora") { model.allowTemporarily(key, minutes: 60) }
        Divider()
        if model.isAllowed(key) {
            Button("Blocca") { model.setAllowed(key, false) }
        } else {
            Button("Consenti") { model.setAllowed(key, true) }
        }
        if model.temporaryExpiry(key) != nil {
            Button("Annulla consenso temporaneo") { model.settings.tempAllowed[key] = nil }
        }
        if let path = AppCatalog.shared.path(for: key) {
            Divider()
            Button("Mostra nel Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        }
    }
}
