import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import os

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // MARK: - Stato pubblicato

    @Published var settings = AppSettings() {
        didSet { settingsChanged() }
    }
    @Published private(set) var usage = UsageStore()
    @Published private(set) var session = SessionUsage()
    @Published private(set) var knownApps: [String: KnownApp] = [:]
    @Published private(set) var filterConnected = false
    @Published private(set) var filterVersion: String?
    @Published private(set) var openFlows = 0
    /// Velocità internet attuale in byte/s (solo traffico che passa dal filtro, reti locali escluse).
    @Published private(set) var rateIn: Double = 0
    @Published private(set) var rateOut: Double = 0
    @Published private(set) var appRates: [String: Double] = [:]
    /// Ultimi campioni (circa 2 minuti) per il grafico.
    @Published private(set) var rateHistory: [RateSample] = []
    private var lastRateSampleAt: Date?
    @Published private(set) var limitBlocking = false
    @Published private(set) var lastReportAt: Date?
    @Published private(set) var operatorStore = OperatorStore()
    @Published private(set) var currentOperatorID: String?
    @Published private(set) var operatorCheckedAt: Date?
    @Published private(set) var operatorLookupRunning = false
    @Published var launchAtLogin = LoginItem.isEnabled
    @Published var showWelcome = false
    /// Sezione da mostrare alla prossima apertura della finestra (es. dal pannello della barra dei menu).
    @Published var requestedSection: MainSection?

    let extensionManager = ExtensionManager()
    let network = NetworkMonitor()
    let notifier = Notifier()
    let updater = Updater()
    let speedTester = SpeedTester()
    let lan = LANMonitor()

    private let client = FilterClient()
    private let log = Logger(subsystem: "DataLeash", category: "model")
    private var timer: Timer?
    private var started = false
    private var loading = false
    private var lastPushed: FilterState?
    private var lastPushAt = Date.distantPast
    private var lastNotified: [String: Date] = [:]
    private var saveWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    /// Traffico in attesa che l'operatore venga riconosciuto: giorno -> app -> contatore.
    private var pendingOperatorUsage: [String: [String: ByteCounter]] = [:]
    private var pendingSince: Date?
    private var lookupGeneration = 0
    private let dataDir: URL
    /// Altre chiavi della stessa app (stessa firma, cartella diversa) -> chiave principale.
    private var aliases: [String: String] = [:]

    nonisolated static let supportDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("DataLeash", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private init() {
        dataDir = Self.supportDirectory
    }

    // MARK: - Avvio

    func start() {
        guard !started else { return }
        started = true
        load()

        extensionManager.objectWillChange
            .merge(with: network.objectWillChange)
            .merge(with: updater.objectWillChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        notifier.onAction = { [weak self] action, key in self?.handleNotificationAction(action, key: key) }
        notifier.setup()

        updater.onNewVersion = { [weak self] version in
            self?.notifier.notify(id: "update-\(version)", title: "Aggiornamento disponibile",
                                  body: "DataLeash \(version) è pronta. Installala dalle Impostazioni o dal menu.")
        }
        updater.onUpdated = { [weak self] version in
            self?.notifier.notify(id: "updated-\(version)", title: "DataLeash aggiornata",
                                  body: "Ora stai usando la versione \(version).")
        }
        updater.canInstallNow = { [weak self] in self?.canRestartForUpdate ?? false }
        updater.start()

        network.onChange = { [weak self] in
            self?.evaluateAutomation()
            self?.networkChanged()
            self?.lan.networkChanged()
        }
        lan.environment = { [weak self] in
            guard let n = self?.network else { return ("", false) }
            return (n.interfaceName, n.isConnected && !n.isExpensive && !n.isConstrained)
        }
        lan.onNewDevice = { [weak self] d in
            self?.notifier.notify(id: "lan-\(d.id)", title: "Nuovo dispositivo in rete",
                                  body: "\(d.name) (\(d.ip)) si è collegato alla tua rete.")
        }
        lan.start()
        network.start()

        extensionManager.onInstalledBuild = { [weak self] in self?.client.setInstalledBuild($0) }
        extensionManager.refresh()
        applyDockPolicy()
        showWelcome = !settings.onboardingDone

        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    // MARK: - Persistenza

    private func url(_ name: String) -> URL { dataDir.appendingPathComponent(name) }

    #if SNAPSHOT
    /// Solo per le immagini di controllo dell'interfaccia: carica i dati senza avviare filtro e notifiche.
    func loadForSnapshot(active: Bool) {
        load()
        filterConnected = true
        extensionManager.markReadyForSnapshot()
        settings.active = active
        currentOperatorID = operatorStore.operators.keys.first
        rateIn = 1_240_000; rateOut = 38_000
        rateHistory = (0..<60).map { i in
            RateSample(date: Date().addingTimeInterval(Double(i - 60) * 2), bytesIn: 900_000 + 600_000 * sin(Double(i) / 5), bytesOut: 60_000)
        }
        if let k = sortedApps().first?.key { appRates[k] = 1_100_000 }
        if active {
            let keys = sortedApps(includeSystem: false).prefix(6).map(\.key)
            for k in keys.prefix(3) { setAllowed(k, true) }
            if keys.count > 4 { allowTemporarily(keys[4], minutes: 15) }
            session = SessionUsage(start: Date().addingTimeInterval(-3600), end: nil, apps: todayTotals)
        }
    }
    #endif

    private func load() {
        loading = true
        defer { loading = false }
        if let d = try? Data(contentsOf: url("settings.json")), let s = Coder.decode(AppSettings.self, from: d) {
            settings = s
        }
        if let d = try? Data(contentsOf: url("usage.json")), let u = Coder.decode(UsageStore.self, from: d) {
            usage = u
        }
        if let d = try? Data(contentsOf: url("session.json")), let s = Coder.decode(SessionUsage.self, from: d) {
            session = s
        }
        if let d = try? Data(contentsOf: url("apps.json")), let a = Coder.decode([String: KnownApp].self, from: d) {
            knownApps = a
        }
        if let d = try? Data(contentsOf: url("operators.json")), let o = Coder.decode(OperatorStore.self, from: d) {
            operatorStore = o
        }
        if let d = try? Data(contentsOf: url("aliases.json")), let a = Coder.decode([String: String].self, from: d) {
            aliases = a
        }
        unifyApps()
        if settings.currentProfileID == nil || profile(id: settings.currentProfileID) == nil {
            settings.currentProfileID = settings.profiles.first?.id
        }
        usage.prune()
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func saveNow() {
        let files: [(String, Data)] = [
            ("settings.json", Coder.encode(settings)),
            ("usage.json", Coder.encode(usage)),
            ("session.json", Coder.encode(session)),
            ("apps.json", Coder.encode(knownApps)),
            ("operators.json", Coder.encode(operatorStore)),
            ("aliases.json", Coder.encode(aliases)),
        ]
        let dir = dataDir
        DispatchQueue.global(qos: .utility).async {
            for (name, data) in files {
                try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
            }
        }
    }

    /// Icona nel Dock: .regular la mostra, .accessory la nasconde (resta la barra dei menu).
    func applyDockPolicy() {
        let policy: NSApplication.ActivationPolicy = settings.showInDock ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        if policy == .accessory {
            // Nascondendo il Dock macOS può portare via la finestra: riportala davanti.
            DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
        }
    }

    private func settingsChanged() {
        guard !loading else { return }
        applyDockPolicy()
        scheduleSave()
        pushStateIfNeeded()
    }

    // MARK: - Ciclo periodico

    private func tick() {
        expireTemporaryAllowances()
        client.drainReport { [weak self] report in
            self?.handle(report)
        }
        if Date().timeIntervalSince(lastPushAt) > 30 { pushState(force: true) }
        periodicOperatorCheck()
    }

    @Published private(set) var disconnectedSince: Date?
    /// L'estensione risponde ma macOS non le fa filtrare il traffico: niente blocchi né conteggi.
    @Published private(set) var filterIdle = false
    private var idleSince: Date?

    private func checkFiltering(_ filtering: Bool?) {
        guard filtering == false, extensionManager.status == .active, extensionManager.filterEnabled else {
            idleSince = nil
            if filterIdle { filterIdle = false; log.notice("Il filtro è ripartito") }
            return
        }
        let since = idleSince ?? Date()
        idleSince = since
        guard Date().timeIntervalSince(since) > 10 else { return }
        if !filterIdle { filterIdle = true; log.error("Il filtro non è in funzione: lo riavvio") }
        extensionManager.restartFilter()
    }

    private func handle(_ report: FilterReport?) {
        guard let report else {
            if filterConnected { log.notice("Connessione XPC persa") }
            filterConnected = false
            recordRates([:])
            // Estensione attiva ma servizio XPC irraggiungibile: riavvia il filtro.
            let since = disconnectedSince ?? Date()
            disconnectedSince = since
            if Date().timeIntervalSince(since) > 15,
               extensionManager.status == .active, extensionManager.filterEnabled {
                extensionManager.restartFilter()
                client.reset()
            }
            return
        }
        disconnectedSince = nil
        if !filterConnected {
            filterConnected = true
            log.notice("Connessione XPC attiva")
            pushState(force: true)
            client.version { [weak self] v in self?.filterVersion = v }
        }
        checkFiltering(report.filtering)
        openFlows = report.openFlows
        lastReportAt = Date()
        recordRates(UsageStore.remap(report.apps.mapValues { $0.counter }) { self.primaryKey($0) })
        guard !report.isEmpty else { return }

        let now = Date()
        for (rawKey, entry) in report.apps {
            let key = resolveKey(rawKey, path: entry.path)
            var app = knownApps[key] ?? KnownApp(key: key, name: AppCatalog.shared.displayName(for: key, path: entry.path, fallback: entry.name))
            app.lastSeen = now
            if let path = entry.path, path != app.path {
                app.path = path
                AppCatalog.shared.setPath(path, for: key)
            }
            if entry.blockedFlows > 0 {
                app.lastBlocked = entry.lastBlocked ?? now
                app.blockedCount += entry.blockedFlows
                maybeNotifyBlocked(key: key, name: app.name)
            }
            knownApps[key] = app

            if !entry.counter.isZero {
                usage.add(entry.counter, app: key, operatorID: currentOperatorID, on: now)
                if currentOperatorID == nil { bufferForOperator(entry.counter, app: key, date: now) }
                if settings.active {
                    let onPart = entry.counter.onlyOn
                    if !onPart.isZero { session.apps[key, default: ByteCounter()].add(onPart) }
                }
            }
        }
        checkLimits()
        scheduleSave()
    }

    // MARK: - Identità delle app

    private func primaryKey(_ raw: String) -> String {
        let key = AppKey.canonical(raw)
        return aliases[key] ?? key
    }

    /// Chiave principale di un'app; riconosce la stessa app installata in un'altra cartella.
    private func resolveKey(_ raw: String, path: String?) -> String {
        let key = primaryKey(raw)
        guard knownApps[key] == nil, let path, key.hasSuffix(".app"), !key.hasPrefix(AppKey.simulatorPrefix) else { return key }
        let name = AppCatalog.shared.displayName(for: key, path: path, fallback: key)
        for other in knownApps.values where other.name == name && other.isBundle {
            if let otherPath = other.path, AppCatalog.sameSignedApp(path, otherPath) {
                aliases[key] = other.key
                return other.key
            }
        }
        return key
    }

    /// Unisce i doppioni già registrati (vecchie versioni, Simulatore) e aggiorna nomi e percorsi.
    private func unifyApps() {
        let fm = FileManager.default
        var merged: [String: KnownApp] = [:]
        var renames: [String: String] = [:]
        // Prima le più recenti: decidono percorso e nome della voce unita.
        for app in knownApps.values.sorted(by: { $0.lastSeen > $1.lastSeen }) {
            var key = primaryKey(app.key)
            let path = app.path ?? app.key
            let exists = path.hasPrefix("/") && fm.fileExists(atPath: path)
            let name = AppCatalog.shared.displayName(for: key, path: exists ? path : nil, fallback: AppKey.fallbackName(app.key))
            if merged[key] == nil, exists, key.hasSuffix(".app"), !key.hasPrefix(AppKey.simulatorPrefix),
               let twin = merged.values.first(where: { $0.name == name && $0.isBundle }),
               let twinPath = twin.path, AppCatalog.sameSignedApp(path, twinPath) {
                aliases[key] = twin.key
                key = twin.key
            }
            renames[app.key] = key
            if var m = merged[key] {
                m.firstSeen = min(m.firstSeen, app.firstSeen)
                m.lastBlocked = [m.lastBlocked, app.lastBlocked].compactMap { $0 }.max()
                m.blockedCount += app.blockedCount
                if m.path == nil, exists { m.path = path; m.name = name }
                merged[key] = m
            } else {
                var m = app
                m.key = key
                m.name = name
                m.path = exists ? path : nil
                merged[key] = m
            }
        }
        for app in merged.values { if let p = app.path { AppCatalog.shared.setPath(p, for: app.key) } }

        let map: (String) -> String = { renames[$0] ?? self.primaryKey($0) }
        let changed = renames.contains { $0.key != $0.value }
        if changed { backupBeforeUnify() }
        knownApps = merged
        guard changed else { return }
        usage.remapApps(map)
        session.apps = UsageStore.remap(session.apps, map)
        for i in settings.profiles.indices {
            settings.profiles[i].allowed = Set(settings.profiles[i].allowed.map(map))
        }
        settings.tempAllowed = Dictionary(settings.tempAllowed.map { (map($0.key), $0.value) }, uniquingKeysWith: max)
        log.notice("App unite: \(renames.count, privacy: .public) -> \(merged.count, privacy: .public)")
        scheduleSave()
    }

    /// Copia dei dati fatta una sola volta, prima della prima unione.
    private func backupBeforeUnify() {
        let fm = FileManager.default
        let dir = url("backup-prima-unione-app")
        guard !fm.fileExists(atPath: dir.path) else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in ["settings.json", "usage.json", "session.json", "apps.json", "operators.json"] {
            try? fm.copyItem(at: url(name), to: dir.appendingPathComponent(name))
        }
    }

    // MARK: - Velocità

    private func recordRates(_ counters: [String: ByteCounter]) {
        let now = Date()
        let dt = lastRateSampleAt.map { now.timeIntervalSince($0) } ?? 2
        lastRateSampleAt = now
        guard dt > 0.2 else { return }
        let inBytes = counters.values.reduce(Int64(0)) { $0 + $1.bytesIn }
        let outBytes = counters.values.reduce(Int64(0)) { $0 + $1.bytesOut }
        // Media mobile: i report del sistema arrivano a scatti.
        let a = 0.6
        rateIn = a * Double(inBytes) / dt + (1 - a) * rateIn
        rateOut = a * Double(outBytes) / dt + (1 - a) * rateOut
        if rateIn < 50 { rateIn = 0 }
        if rateOut < 50 { rateOut = 0 }

        var rates: [String: Double] = [:]
        for key in Set(appRates.keys).union(counters.keys) {
            let current = Double(counters[key]?.total ?? 0) / dt
            let value = a * current + (1 - a) * (appRates[key] ?? 0)
            if value >= 100 { rates[key] = value }
        }
        appRates = rates

        if rateIn > 0 || rateOut > 0 {
            log.debug("Velocità ↓\(Int(self.rateIn), privacy: .public) ↑\(Int(self.rateOut), privacy: .public) B/s")
        }
        rateHistory.append(RateSample(date: now, bytesIn: rateIn, bytesOut: rateOut))
        if rateHistory.count > 60 { rateHistory.removeFirst(rateHistory.count - 60) }
    }

    // MARK: - Stato verso l'estensione

    var currentFilterState: FilterState {
        var s = FilterState()
        s.active = settings.active
        s.allowed = currentProfile?.allowed ?? []
        s.tempAllowed = settings.tempAllowed.filter { $0.value > Date() }
        // Il filtro non conosce gli alias: riceve anche le altre chiavi della stessa app.
        for (alias, primary) in aliases {
            if s.allowed.contains(primary) { s.allowed.insert(alias) }
            if let until = s.tempAllowed[primary] { s.tempAllowed[alias] = until }
        }
        s.blockAll = limitBlocking
        s.deepInspection = settings.deepInspection
        return s
    }

    private func pushStateIfNeeded() {
        if currentFilterState != lastPushed { pushState(force: true) }
    }

    func pushState(force: Bool = false) {
        let state = currentFilterState
        guard force || state != lastPushed else { return }
        lastPushAt = Date()
        client.setState(state) { [weak self] ok in
            guard let self else { return }
            if ok {
                self.lastPushed = state
            } else {
                self.lastPushed = nil
            }
        }
    }

    // MARK: - Interruttore generale

    var isActive: Bool { settings.active }

    func setActive(_ active: Bool, byRule rule: UUID? = nil) {
        guard settings.active != active || rule != nil else { return }
        if active {
            if !settings.active {
                session = SessionUsage(start: Date(), end: nil, apps: [:])
                settings.notifiedLimitKeys.removeAll { $0.hasPrefix("session-") }
            }
            settings.autoActivatedByRule = rule
        } else {
            session.end = Date()
            settings.autoActivatedByRule = nil
        }
        settings.active = active
        checkLimits()
    }

    func toggleActive() { setActive(!settings.active) }

    // MARK: - Profili e regole per app

    var currentProfile: Profile? { profile(id: settings.currentProfileID) }

    func profile(id: UUID?) -> Profile? {
        guard let id else { return nil }
        return settings.profiles.first { $0.id == id }
    }

    func isAllowed(_ key: String, in profileID: UUID? = nil) -> Bool {
        let p = profileID.flatMap { profile(id: $0) } ?? currentProfile
        return p?.allowed.contains(key) ?? false
    }

    /// App che restano in rete con il profilo in uso, comprese quelle consentite per un tempo limitato.
    var allowedCount: Int {
        let allowed = currentProfile?.allowed ?? []
        return allowed.count + settings.tempAllowed.keys.filter { !allowed.contains($0) && temporaryExpiry($0) != nil }.count
    }

    var allowedCountText: String { allowedCount == 1 ? "1 app consentita" : "\(allowedCount) app consentite" }

    func setAllowed(_ key: String, _ allowed: Bool, in profileID: UUID? = nil) {
        guard let id = profileID ?? settings.currentProfileID,
              let index = settings.profiles.firstIndex(where: { $0.id == id }) else { return }
        if allowed {
            settings.profiles[index].allowed.insert(key)
        } else {
            settings.profiles[index].allowed.remove(key)
            settings.tempAllowed[key] = nil
        }
    }

    func allowTemporarily(_ key: String, minutes: Int) {
        settings.tempAllowed[key] = Date().addingTimeInterval(TimeInterval(minutes * 60))
    }

    func temporaryExpiry(_ key: String) -> Date? {
        guard let d = settings.tempAllowed[key], d > Date() else { return nil }
        return d
    }

    /// App sempre consentite dal filtro (DNS, DataLeash stessa).
    func isAlwaysAllowed(_ key: String) -> Bool {
        key == DLConstants.dnsResponderPath || key == DLConstants.unknownAppKey || key.hasSuffix("/DataLeash.app")
    }

    func rule(for key: String) -> AppRule {
        if isAlwaysAllowed(key) { return .always }
        if isAllowed(key) { return .allowed }
        if let until = temporaryExpiry(key) { return .temporary(until) }
        return .blocked
    }

    /// L'app può usare la rete in questo momento?
    func isEffectivelyAllowed(_ key: String) -> Bool {
        currentFilterState.permits(key) || key == DLConstants.dnsResponderPath
    }

    private func expireTemporaryAllowances() {
        let now = Date()
        let expired = settings.tempAllowed.filter { $0.value <= now }
        guard !expired.isEmpty else { return }
        for key in expired.keys { settings.tempAllowed[key] = nil }
    }

    func selectProfile(_ id: UUID) {
        settings.currentProfileID = id
    }

    @discardableResult
    func addProfile(name: String = "Nuovo profilo", copying source: Profile? = nil) -> UUID {
        var p = Profile(name: name)
        if let source { p.allowed = source.allowed }
        settings.profiles.append(p)
        return p.id
    }

    func deleteProfile(_ id: UUID) {
        guard settings.profiles.count > 1 else { return }
        settings.profiles.removeAll { $0.id == id }
        if settings.currentProfileID == id { settings.currentProfileID = settings.profiles.first?.id }
        for i in settings.rules.indices where settings.rules[i].profileID == id {
            settings.rules[i].profileID = nil
        }
    }

    func renameProfile(_ id: UUID, to name: String) {
        guard let i = settings.profiles.firstIndex(where: { $0.id == id }) else { return }
        settings.profiles[i].name = name
    }

    // MARK: - Elenco app

    /// App ordinate: prima quelle con consumi oggi, poi per ultimo utilizzo.
    func sortedApps(includeSystem: Bool? = nil, recentDays: Int? = nil, by counters: [String: ByteCounter]? = nil) -> [KnownApp] {
        let showSystem = includeSystem ?? settings.showSystemProcesses
        let today = counters ?? todayTotals
        let cutoff = recentDays.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()) }
        return knownApps.values
            .filter { showSystem || !AppCatalog.isService($0.key) }
            .filter { app in cutoff.map { app.lastSeen >= $0 } ?? true }
            .sorted { a, b in
                let ta = today[a.key]?.total ?? 0, tb = today[b.key]?.total ?? 0
                if ta != tb { return ta > tb }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
    }

    func forgetApp(_ key: String) {
        knownApps[key] = nil
        scheduleSave()
    }

    // MARK: - Statistiche

    var todayTotals: [String: ByteCounter] { usage.totals(from: Date(), to: Date()) }
    var todayTotal: ByteCounter { todayTotals.values.reduce(ByteCounter(), +) }

    func billingPeriodStart(for date: Date = Date(), renewalDay: Int? = nil) -> Date {
        let renewal = renewalDay ?? settings.cycleDay
        let cal = Calendar.current
        func start(inMonthOf d: Date) -> Date {
            let comps = cal.dateComponents([.year, .month], from: d)
            let monthStart = cal.date(from: comps) ?? d
            let days = cal.range(of: .day, in: .month, for: monthStart)?.count ?? 28
            let day = min(max(renewal, 1), days)
            return cal.date(byAdding: .day, value: day - 1, to: monthStart) ?? monthStart
        }
        let thisMonth = start(inMonthOf: date)
        if cal.startOfDay(for: date) >= thisMonth { return thisMonth }
        let prev = cal.date(byAdding: .month, value: -1, to: date) ?? date
        return start(inMonthOf: prev)
    }

    func billingPeriodEnd(renewalDay: Int? = nil) -> Date {
        let start = billingPeriodStart(renewalDay: renewalDay)
        let nextStart = billingPeriodStart(for: Calendar.current.date(byAdding: .month, value: 1, to: start) ?? start,
                                           renewalDay: renewalDay)
        return Calendar.current.date(byAdding: .day, value: -1, to: nextStart) ?? nextStart
    }

    var planTotal: ByteCounter {
        usage.totals(from: billingPeriodStart(), to: Date()).values.reduce(ByteCounter(), +)
    }

    func dateRange(for period: StatsPeriod) -> (Date, Date) {
        let now = Date()
        let cal = Calendar.current
        switch period {
        case .session: return (session.start ?? now, now)
        case .today: return (now, now)
        case .week: return (cal.date(byAdding: .day, value: -6, to: now) ?? now, now)
        case .month30: return (cal.date(byAdding: .day, value: -29, to: now) ?? now, now)
        case .plan: return (billingPeriodStart(), now)
        }
    }

    func totals(for period: StatsPeriod, operatorID: String? = nil) -> [String: ByteCounter] {
        if period == .session && operatorID == nil { return session.apps }
        let (s, e) = dateRange(for: period)
        return usage.totals(from: s, to: e, operatorID: operatorID)
    }

    func menuBarValue() -> Int64? {
        switch settings.menuBarMetric {
        case .session: return settings.active ? session.total.total : nil
        case .today: return todayTotal.total
        case .plan: return planTotal.total
        case .operatorPeriod: return currentOperator.map { operatorPeriodTotal($0).total }
        case .none, .speed: return nil
        }
    }

    func resetStatistics() {
        usage = UsageStore()
        session = SessionUsage(start: settings.active ? Date() : nil)
        for key in knownApps.keys { knownApps[key]?.blockedCount = 0 }
        scheduleSave()
    }

    func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "DataLeash-consumi-\(UsageStore.dayKey(Date())).csv"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var lines = ["giorno;operatore;asn;app;percorso;scaricati_accesa;inviati_accesa;scaricati_spenta;inviati_spenta;totale"]
        func clean(_ s: String) -> String { s.replacingOccurrences(of: ";", with: ",") }
        for day in usage.days.keys.sorted() {
            // Giorni registrati prima del rilevamento operatori: tutto sotto "sconosciuto".
            let perOperator = usage.byOperator[day] ?? [NetOperator.unknownID: usage.days[day] ?? [:]]
            for (op, apps) in perOperator.sorted(by: { $0.key < $1.key }) {
                let opName = clean(operatorName(op))
                for (key, c) in apps.sorted(by: { $0.value.total > $1.value.total }) {
                    let name = clean(knownApps[key]?.name ?? AppCatalog.shared.displayName(for: key, fallback: key))
                    lines.append("\(day);\(opName);\(op);\(name);\(key);\(c.inOn);\(c.outOn);\(c.inOff);\(c.outOff);\(c.total)")
                }
            }
        }
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Operatori

    var currentOperator: NetOperator? {
        currentOperatorID.flatMap { operatorStore.operators[$0] }
    }

    func operatorName(_ id: String) -> String {
        if id == NetOperator.unknownID { return "Non riconosciuto" }
        return operatorStore.operators[id]?.displayName ?? id
    }

    /// Operatori ordinati per ultimo utilizzo.
    var sortedOperators: [NetOperator] {
        operatorStore.operators.values.sorted { $0.lastSeen > $1.lastSeen }
    }

    func operatorPeriodTotal(_ op: NetOperator) -> ByteCounter {
        usage.totals(from: billingPeriodStart(renewalDay: op.cycleDay), to: Date(), operatorID: op.id)
            .values.reduce(ByteCounter(), +)
    }

    func operatorTotal(_ id: String, period: StatsPeriod) -> ByteCounter {
        let (s, e) = dateRange(for: period == .session ? .today : period)
        return usage.totals(from: s, to: e, operatorID: id).values.reduce(ByteCounter(), +)
    }

    func updateOperator(_ id: String, _ change: (inout NetOperator) -> Void) {
        guard var op = operatorStore.operators[id] else { return }
        change(&op)
        operatorStore.operators[id] = op
        scheduleSave()
    }

    func forgetOperator(_ id: String) {
        operatorStore.operators[id] = nil
        operatorStore.signatures = operatorStore.signatures.filter { $0.value != id }
        if currentOperatorID == id { currentOperatorID = nil }
        scheduleSave()
    }

    private func networkChanged() {
        guard settings.operatorLookup else { return }
        let signature = network.networkSignature
        // Rete già vista: attribuzione immediata, poi verifica in background.
        let known = operatorStore.signatures[signature]
        if currentOperatorID != known {
            currentOperatorID = known
            if known == nil { pendingSince = pendingSince ?? Date() }
        }
        // Lascia qualche secondo alla rete per assestarsi.
        lookupGeneration += 1
        let generation = lookupGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, generation == self.lookupGeneration else { return }
            self.refreshOperator()
        }
    }

    private func periodicOperatorCheck() {
        guard settings.operatorLookup, !operatorLookupRunning, network.isConnected else {
            // Offline o rilevamento spento: il traffico in attesa va a "sconosciuto" dopo 60 s.
            flushPendingIfStale()
            return
        }
        let interval: TimeInterval = network.isExpensive ? 600 : 3600
        let retry: TimeInterval = 30
        let last = operatorCheckedAt ?? .distantPast
        let due = currentOperatorID == nil ? retry : interval
        if Date().timeIntervalSince(last) > due { refreshOperator() }
        flushPendingIfStale()
    }

    func refreshOperator() {
        guard network.isConnected, !operatorLookupRunning else { return }
        operatorLookupRunning = true
        let signature = network.networkSignature
        let expensive = network.isExpensive
        OperatorLookup.lookup(interface: network.primaryInterface) { [weak self] info in
            guard let self else { return }
            self.operatorLookupRunning = false
            self.operatorCheckedAt = Date()
            guard let info else {
                self.log.notice("Operatore non rilevato")
                return
            }
            // La rete è cambiata durante la richiesta: il risultato non è affidabile.
            guard signature == self.network.networkSignature else { return }
            self.applyOperator(info, signature: signature, expensive: expensive)
        }
    }

    private func applyOperator(_ info: OperatorInfo, signature: String, expensive: Bool) {
        let now = Date()
        var op = operatorStore.operators[info.asn] ?? NetOperator(id: info.asn, org: info.org)
        op.org = info.org
        op.lastSeen = now
        if expensive { op.seenOnExpensive = true }
        let isNew = operatorStore.operators[info.asn] == nil
        operatorStore.operators[info.asn] = op
        operatorStore.signatures[signature] = info.asn
        if currentOperatorID != info.asn {
            log.notice("Operatore: \(info.asn, privacy: .public) \(info.org, privacy: .public)")
            if isNew {
                notifier.notify(id: "operator-\(info.asn)", title: "Nuovo operatore rilevato",
                                body: "\(info.org) (\(info.asn)). Puoi rinominarlo nella sezione Operatori.")
            }
        }
        currentOperatorID = info.asn
        flushPending(to: info.asn)
        scheduleSave()
    }

    private func bufferForOperator(_ counter: ByteCounter, app: String, date: Date) {
        let day = UsageStore.dayKey(date)
        pendingOperatorUsage[day, default: [:]][app, default: ByteCounter()].add(counter)
        if pendingSince == nil { pendingSince = date }
    }

    private func flushPending(to operatorID: String) {
        for (day, apps) in pendingOperatorUsage {
            for (app, counter) in apps {
                usage.addOperatorOnly(counter, app: app, operatorID: operatorID, dayKey: day)
            }
        }
        pendingOperatorUsage.removeAll()
        pendingSince = nil
    }

    private func flushPendingIfStale() {
        guard let since = pendingSince, Date().timeIntervalSince(since) > 60 else { return }
        if currentOperatorID == nil && !operatorLookupRunning {
            flushPending(to: NetOperator.unknownID)
        }
    }

    // MARK: - Limiti

    func used(for period: LimitPeriod) -> Int64 {
        let pick: (ByteCounter) -> Int64 = { [settings] c in settings.limitsOnlyWhenActive ? c.on : c.total }
        switch period {
        case .session: return session.total.total
        case .day: return pick(todayTotal)
        case .month: return pick(planTotal)
        }
    }

    private func periodInstance(_ period: LimitPeriod) -> String {
        switch period {
        case .session: return "session-\(Int(session.start?.timeIntervalSince1970 ?? 0))"
        case .day: return "day-\(UsageStore.dayKey(Date()))"
        case .month: return "month-\(UsageStore.dayKey(billingPeriodStart()))"
        }
    }

    var limitOverrideActive: Bool {
        (settings.limitOverrideUntil ?? .distantPast) > Date()
    }

    func checkLimits() {
        var shouldBlock = false
        for limit in settings.limits where limit.enabled && limit.bytes > 0 {
            if limit.period == .session && !settings.active { continue }
            let used = used(for: limit.period)
            let pct = Double(used) / Double(limit.bytes) * 100
            let instance = periodInstance(limit.period)
            if pct >= 100 {
                if limit.block && !limitOverrideActive { shouldBlock = true }
                notifyLimitOnce(key: "\(instance)-\(limit.id)-100",
                                title: "Limite raggiunto",
                                body: "\(limit.period.label): \(Bytes.format(used)) su \(Bytes.format(limit.bytes))." + (limit.block ? " La rete è bloccata." : ""))
            } else if pct >= Double(limit.warnPercent) {
                notifyLimitOnce(key: "\(instance)-\(limit.id)-warn",
                                title: "Limite quasi raggiunto",
                                body: "\(limit.period.label): \(Int(pct))% usato (\(Bytes.format(used)) su \(Bytes.format(limit.bytes))).")
            }
        }
        // Limite facoltativo di ogni operatore: solo avvisi.
        for op in operatorStore.operators.values where op.limitBytes > 0 {
            let used = operatorPeriodTotal(op).total
            let pct = Double(used) / Double(op.limitBytes) * 100
            let instance = "op-\(op.id)-\(UsageStore.dayKey(billingPeriodStart(renewalDay: op.renewalDay)))"
            if pct >= 100 {
                notifyLimitOnce(key: "\(instance)-100", title: "\(op.displayName): limite raggiunto",
                                body: "Hai usato \(Bytes.format(used)) su \(Bytes.format(op.limitBytes)). Si rinnova il giorno \(op.renewalDay).")
            } else if pct >= 80 {
                notifyLimitOnce(key: "\(instance)-80", title: "\(op.displayName): 80% del limite",
                                body: "Hai usato \(Bytes.format(used)) su \(Bytes.format(op.limitBytes)). Restano \(Bytes.format(op.limitBytes - used)).")
            }
        }
        if shouldBlock != limitBlocking {
            limitBlocking = shouldBlock
            pushState(force: true)
        }
    }

    private func notifyLimitOnce(key: String, title: String, body: String) {
        guard !settings.notifiedLimitKeys.contains(key) else { return }
        settings.notifiedLimitKeys.append(key)
        if settings.notifiedLimitKeys.count > 200 { settings.notifiedLimitKeys.removeFirst(100) }
        notifier.notify(id: key, title: title, body: body)
    }

    func overrideLimitsUntilTomorrow() {
        let cal = Calendar.current
        settings.limitOverrideUntil = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))
        checkLimits()
    }

    // MARK: - Attivazione automatica

    func ruleMatches(_ rule: AutoRule) -> Bool {
        guard rule.enabled, network.isConnected else { return false }
        switch rule.condition {
        case .expensive: return network.isExpensive
        case .constrained: return network.isConstrained
        case .ssid:
            guard let ssid = network.ssid else { return false }
            return rule.ssidList.contains { $0.caseInsensitiveCompare(ssid) == .orderedSame }
        }
    }

    func evaluateAutomation() {
        if let rule = settings.rules.first(where: ruleMatches) {
            guard !settings.active else { return }
            if let pid = rule.profileID, profile(id: pid) != nil { settings.currentProfileID = pid }
            setActive(true, byRule: rule.id)
            notifier.notify(id: "auto-on", title: "DataLeash attivata",
                            body: "\(rule.condition.label)" + (rule.condition == .ssid ? " (\(network.ssid ?? ""))" : "") + " — profilo \(currentProfile?.name ?? "").")
        } else if settings.active, settings.autoActivatedByRule != nil, settings.autoOff {
            setActive(false)
            notifier.notify(id: "auto-off", title: "DataLeash disattivata",
                            body: "La rete che l'aveva attivata non è più in uso.")
        }
    }

    // MARK: - Notifiche

    private func maybeNotifyBlocked(key: String, name: String) {
        guard settings.notifyBlocked, settings.active || limitBlocking else { return }
        let now = Date()
        if let last = lastNotified[key], now.timeIntervalSince(last) < 600 { return }
        lastNotified[key] = now
        notifier.notifyBlocked(key: key, name: name)
    }

    private func handleNotificationAction(_ action: Notifier.Action, key: String?) {
        switch action {
        case .allow15: if let key { allowTemporarily(key, minutes: 15) }
        case .allow60: if let key { allowTemporarily(key, minutes: 60) }
        case .allowAlways: if let key { setAllowed(key, true) }
        case .open: openMainWindow()
        }
    }

    // MARK: - Finestra

    var openWindowAction: (() -> Void)?

    func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction?()
        }
    }

    /// Il riavvio per un aggiornamento non deve disturbare: niente finestre o pannello aperti né test in corso,
    /// e mai su una rete a consumo, perché mentre il filtro si riavvia le app non sono bloccate.
    private var canRestartForUpdate: Bool {
        guard network.isConnected, !network.isExpensive, !network.isConstrained,
              !speedTester.phase.running else { return false }
        return !NSApp.windows.contains {
            ($0.isVisible || $0.isMiniaturized) && $0.className != "NSStatusBarWindow"
        }
    }

    // MARK: - Impostazioni varie

    func setLaunchAtLogin(_ on: Bool) {
        do {
            try LoginItem.set(on)
        } catch {
            log.error("Login item: \(error.localizedDescription, privacy: .public)")
        }
        launchAtLogin = LoginItem.isEnabled
    }

    func completeOnboarding() {
        settings.onboardingDone = true
        showWelcome = false
    }

    // MARK: - Stato complessivo

    enum Health {
        case ok, needsInstall, needsApproval, filterOff, notConnected, notFiltering
    }

    var health: Health {
        switch extensionManager.status {
        case .notInstalled, .failed: return .needsInstall
        case .waitingApproval: return .needsApproval
        case .unknown, .activating: return filterConnected ? .ok : .notConnected
        case .active:
            if !extensionManager.filterEnabled { return .filterOff }
            if !filterConnected { return .notConnected }
            return filterIdle ? .notFiltering : .ok
        }
    }
}
