import SwiftUI

/// Pannello che si apre dalla barra dei menu.
struct MenuBarView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.health != .ok || model.limitBlocking {
                HealthBanner(compact: true)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
            usageStrip
            speedStrip
            operatorStrip
            Divider()
            appList
            Divider()
            footer
        }
        .frame(width: 370)
    }

    // MARK: - Intestazione

    private var header: some View {
        HStack(spacing: 12) {
            PowerButton(active: model.isActive) { model.toggleActive() }
            VStack(alignment: .leading, spacing: 2) {
                Text(model.isActive ? "DataLeash attiva" : "DataLeash spenta")
                    .font(.headline)
                Text(statusLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            profileMenu
        }
        .padding(12)
    }

    private var statusLine: String {
        if model.isActive {
            var parts = ["Solo le app consentite usano la rete"]
            if model.settings.autoActivatedByRule != nil { parts.append("attivata in automatico") }
            return parts.joined(separator: " · ")
        }
        var net = model.network.interfaceLabel
        if let ssid = model.network.ssid { net += " «\(ssid)»" }
        if model.network.isExpensive { net += " · rete a consumo" }
        return "Tutte le app sono consentite · \(net)"
    }

    private var profileMenu: some View {
        Menu {
            ForEach(model.settings.profiles) { p in
                Button {
                    model.selectProfile(p.id)
                } label: {
                    if p.id == model.settings.currentProfileID {
                        Label(p.name, systemImage: "checkmark")
                    } else {
                        Text(p.name)
                    }
                }
            }
        } label: {
            Label(model.currentProfile?.name ?? "Profilo", systemImage: "person.crop.rectangle.stack")
                .labelStyle(.titleAndIcon)
                .font(.caption)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Profilo")
    }

    // MARK: - Consumi

    private var usageStrip: some View {
        HStack(spacing: 0) {
            usageCell(title: "Sessione", value: model.isActive || model.session.start != nil ? model.session.total.total : nil)
            Divider().frame(height: 30)
            usageCell(title: "Oggi", value: model.todayTotal.total)
            Divider().frame(height: 30)
            if model.settings.limitBytes > 0 {
                let used = model.planTotal.total
                VStack(spacing: 3) {
                    Text("Piano").font(.caption2).foregroundStyle(.secondary)
                    Text("\(Bytes.short(used)) / \(Bytes.short(model.settings.limitBytes))")
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    ProgressView(value: min(Double(used) / Double(model.settings.limitBytes), 1))
                        .tint(Theme.brand)
                        .frame(width: 90)
                }
                .frame(maxWidth: .infinity)
            } else {
                usageCell(title: "Questo mese", value: model.planTotal.total)
            }
        }
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.03))
    }

    private var speedStrip: some View {
        HStack(spacing: 10) {
            Image(systemName: "speedometer").foregroundStyle(Theme.brand)
            Label(Bytes.rate(model.rateIn), systemImage: "arrow.down")
                .foregroundStyle(model.rateIn > 0 ? Theme.allowed : .secondary)
            Label(Bytes.rate(model.rateOut), systemImage: "arrow.up")
                .foregroundStyle(model.rateOut > 0 ? Theme.brand : .secondary)
            Spacer()
            Button("Test velocità") {
                model.requestedSection = .speed
                model.openWindowAction = { openWindow(id: "main") }
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            .buttonStyle(.borderless)
        }
        .font(.caption.monospacedDigit())
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.03))
    }

    private var operatorStrip: some View {
        HStack(spacing: 6) {
            Image(systemName: model.currentOperator?.symbol ?? "antenna.radiowaves.left.and.right")
                .foregroundStyle(Theme.brand)
            if let op = model.currentOperator {
                Text(op.displayName).font(.caption.weight(.semibold)).lineLimit(1)
                Spacer()
                let period = model.operatorPeriodTotal(op).total
                Text("oggi \(Bytes.short(model.operatorTotal(op.id, period: .today).total)) · \(op.planEnabled ? "periodo" : "mese") \(Bytes.short(period))"
                     + (op.limitBytes > 0 ? " / \(Bytes.short(op.limitBytes))" : ""))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else {
                Text(model.operatorLookupRunning ? "Rilevamento operatore…" : "Operatore non rilevato")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.03))
    }

    private func usageCell(title: String, value: Int64?) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value.map(Bytes.short) ?? "—")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Elenco app

    private var apps: [KnownApp] {
        let list = model.sortedApps(recentDays: 30)
        guard !search.isEmpty else { return list }
        return list.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private var appList: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Cerca app", text: $search)
                    .textFieldStyle(.plain)
                Text(model.isActive ? "Sessione" : "Oggi · regole se accesa")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)

            if apps.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "app.dashed").font(.title2).foregroundStyle(.secondary)
                    Text(search.isEmpty ? "Le app compariranno qui appena usano la rete." : "Nessuna app trovata.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(apps) { app in
                            MenuAppRow(app: app)
                        }
                    }
                }
                .frame(height: min(CGFloat(apps.count) * 36 + 4, 340))
            }
        }
    }

    // MARK: - Piè di pagina

    private var footer: some View {
        HStack {
            Button {
                model.openWindowAction = { openWindow(id: "main") }
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Label("Apri DataLeash", systemImage: "macwindow")
            }
            Spacer()
            if case .available(let version) = model.updater.state {
                Button {
                    Task { await model.updater.install() }
                } label: {
                    Label("Aggiorna a \(version)", systemImage: "arrow.down.circle.fill")
                }
                .foregroundStyle(Theme.brand)
                Spacer()
            } else if model.updater.state == .installing {
                ProgressView().controlSize(.small)
                Spacer()
            }
            Button {
                model.saveNow()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
            } label: {
                Label("Esci", systemImage: "xmark.circle")
            }
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

struct MenuAppRow: View {
    @EnvironmentObject var model: AppModel
    let app: KnownApp
    @State private var hovering = false

    var body: some View {
        let allowed = model.isAllowed(app.key)
        let counter = (model.isActive ? model.session.apps[app.key] : model.todayTotals[app.key]) ?? ByteCounter()

        HStack(spacing: 8) {
            AppIconView(key: app.key, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                if let blocked = app.lastBlocked, Date().timeIntervalSince(blocked) < 3600, !allowed, model.isActive || model.limitBlocking {
                    Text("Bloccata \(blocked, style: .relative) fa")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.blocked)
                }
            }
            Spacer(minLength: 4)
            if let rate = model.appRates[app.key], rate >= 1_000 {
                Text(Bytes.rate(rate))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.allowed)
                    .monospacedDigit()
            }
            if !counter.isZero {
                Text(Bytes.short(counter.total))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            RuleBadge(key: app.key)
            Menu {
                TemporaryAllowMenu(key: app.key)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .opacity(hovering ? 1 : 0.35)
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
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
            Button("Consenti sempre") { model.setAllowed(key, true) }
        }
        if model.temporaryExpiry(key) != nil {
            Button("Annulla consenso temporaneo") { model.settings.tempAllowed[key] = nil }
        }
        if key.hasPrefix("/") {
            Divider()
            Button("Mostra nel Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: key)])
            }
        }
    }
}
