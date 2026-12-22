import Foundation

// MARK: - Profili

struct Profile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var allowed: Set<String> = []
}

// MARK: - Attivazione automatica

enum AutoCondition: String, Codable, CaseIterable, Identifiable {
    case expensive
    case constrained
    case ssid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .expensive: return "Hotspot o rete a consumo"
        case .constrained: return "Modalità dati ridotti"
        case .ssid: return "Rete Wi-Fi specifica"
        }
    }

    var symbol: String {
        switch self {
        case .expensive: return "personalhotspot"
        case .constrained: return "tortoise"
        case .ssid: return "wifi"
        }
    }
}

struct AutoRule: Codable, Identifiable, Hashable {
    var id = UUID()
    var enabled = true
    var condition: AutoCondition = .expensive
    /// Uno o più SSID separati da virgola.
    var ssid = ""
    var profileID: UUID?

    var ssidList: [String] {
        ssid.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

// MARK: - Limiti

enum LimitPeriod: String, Codable, CaseIterable, Identifiable {
    case session, day, month
    var id: String { rawValue }
    var label: String {
        switch self {
        case .session: return "Per sessione"
        case .day: return "Al giorno"
        case .month: return "Per periodo del piano"
        }
    }
}

struct DataLimit: Codable, Identifiable, Hashable {
    var id = UUID()
    var enabled = true
    var period: LimitPeriod = .day
    var bytes: Int64 = 1_000_000_000
    var warnPercent = 80
    var block = false
}

// MARK: - Operatori

/// Operatore di rete, identificato dall'ASN dell'IP pubblico.
struct NetOperator: Codable, Identifiable, Hashable {
    var id: String            // ASN, es. "AS202613"
    var org: String           // intestatario dell'ASN
    var customName = ""       // nome scelto dall'utente (es. "Pianeta Fibra")
    var firstSeen = Date()
    var lastSeen = Date()
    var seenOnExpensive = false
    var isMobileOverride: Bool?
    /// Limite di dati facoltativo: GB e giorno di rinnovo valgono solo se attivo.
    var planEnabled = false
    var planBytes: Int64 = 0
    var renewalDay = 1

    /// Limite effettivo (0 = nessun limite).
    var limitBytes: Int64 { planEnabled ? planBytes : 0 }
    /// Giorno d'inizio del periodo: rinnovo del piano, oppure il 1° del mese.
    var cycleDay: Int { planEnabled ? renewalDay : 1 }

    init(id: String, org: String) {
        self.id = id
        self.org = org
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        org = try c.decode(String.self, forKey: .org)
        customName = try c.decodeIfPresent(String.self, forKey: .customName) ?? ""
        firstSeen = try c.decodeIfPresent(Date.self, forKey: .firstSeen) ?? Date()
        lastSeen = try c.decodeIfPresent(Date.self, forKey: .lastSeen) ?? Date()
        seenOnExpensive = try c.decodeIfPresent(Bool.self, forKey: .seenOnExpensive) ?? false
        isMobileOverride = try c.decodeIfPresent(Bool.self, forKey: .isMobileOverride)
        planBytes = try c.decodeIfPresent(Int64.self, forKey: .planBytes) ?? 0
        renewalDay = try c.decodeIfPresent(Int.self, forKey: .renewalDay) ?? 1
        planEnabled = try c.decodeIfPresent(Bool.self, forKey: .planEnabled) ?? (planBytes > 0)
    }

    var displayName: String { customName.trimmingCharacters(in: .whitespaces).isEmpty ? org : customName }
    var isMobile: Bool { isMobileOverride ?? seenOnExpensive }
    var symbol: String { isMobile ? "antenna.radiowaves.left.and.right" : "house" }

    static let unknownID = "sconosciuto"
}

struct OperatorStore: Codable {
    var operators: [String: NetOperator] = [:]
    /// Firma di rete -> ASN, per riconoscere subito una rete già vista.
    var signatures: [String: String] = [:]
}

/// Regola di un'app nel profilo corrente.
enum AppRule: Equatable {
    case always
    case allowed
    case temporary(Date)
    case blocked
}

// MARK: - App conosciute

struct KnownApp: Codable, Identifiable, Hashable {
    var key: String
    var name: String
    var firstSeen = Date()
    var lastSeen = Date()
    var lastBlocked: Date?
    var blockedCount = 0
    /// Percorso reale più recente: serve per icona, nome e "Mostra nel Finder".
    var path: String?

    var id: String { key }
    var isBundle: Bool { key.hasSuffix(".app") }
}

// MARK: - Impostazioni

struct RateSample: Identifiable {
    let date: Date
    let bytesIn: Double
    let bytesOut: Double
    var id: Date { date }
}

enum MenuBarMetric: String, Codable, CaseIterable, Identifiable {
    case session, today, plan, operatorPeriod, speed, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .session: return "Sessione"
        case .today: return "Oggi"
        case .plan: return "Piano dati"
        case .operatorPeriod: return "Operatore attuale (periodo)"
        case .speed: return "Velocità attuale"
        case .none: return "Nessuno"
        }
    }
}

struct AppSettings: Codable {
    var active = false
    var profiles: [Profile] = [Profile(name: "Essenziale")]
    var currentProfileID: UUID?
    var tempAllowed: [String: Date] = [:]
    var rules: [AutoRule] = []
    var autoOff = true
    var autoActivatedByRule: UUID?
    var limits: [DataLimit] = []
    var limitsOnlyWhenActive = true
    var limitOverrideUntil: Date?
    var notifiedLimitKeys: [String] = []
    var planEnabled = false
    var renewalDay = 1
    var planBytes: Int64 = 0
    var deepInspection = false
    var notifyBlocked = true
    var menuBarMetric: MenuBarMetric = .session
    var operatorLookup = true
    var showInDock = false
    var showSystemProcesses = true
    var onboardingDone = false

    init() {}

    /// Limite effettivo del piano generale (0 = nessun limite).
    var limitBytes: Int64 { planEnabled ? planBytes : 0 }
    /// Giorno d'inizio del periodo: rinnovo del piano, oppure il 1° del mese.
    var cycleDay: Int { planEnabled ? renewalDay : 1 }

    // Decodifica tollerante: le chiavi mancanti prendono il valore predefinito.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        active = try c.decodeIfPresent(Bool.self, forKey: .active) ?? d.active
        profiles = try c.decodeIfPresent([Profile].self, forKey: .profiles) ?? d.profiles
        if profiles.isEmpty { profiles = d.profiles }
        currentProfileID = try c.decodeIfPresent(UUID.self, forKey: .currentProfileID)
        tempAllowed = try c.decodeIfPresent([String: Date].self, forKey: .tempAllowed) ?? [:]
        rules = try c.decodeIfPresent([AutoRule].self, forKey: .rules) ?? []
        autoOff = try c.decodeIfPresent(Bool.self, forKey: .autoOff) ?? d.autoOff
        autoActivatedByRule = try c.decodeIfPresent(UUID.self, forKey: .autoActivatedByRule)
        limits = try c.decodeIfPresent([DataLimit].self, forKey: .limits) ?? []
        limitsOnlyWhenActive = try c.decodeIfPresent(Bool.self, forKey: .limitsOnlyWhenActive) ?? d.limitsOnlyWhenActive
        limitOverrideUntil = try c.decodeIfPresent(Date.self, forKey: .limitOverrideUntil)
        notifiedLimitKeys = try c.decodeIfPresent([String].self, forKey: .notifiedLimitKeys) ?? []
        renewalDay = try c.decodeIfPresent(Int.self, forKey: .renewalDay) ?? d.renewalDay
        planBytes = try c.decodeIfPresent(Int64.self, forKey: .planBytes) ?? d.planBytes
        planEnabled = try c.decodeIfPresent(Bool.self, forKey: .planEnabled) ?? (planBytes > 0)
        deepInspection = try c.decodeIfPresent(Bool.self, forKey: .deepInspection) ?? d.deepInspection
        notifyBlocked = try c.decodeIfPresent(Bool.self, forKey: .notifyBlocked) ?? d.notifyBlocked
        menuBarMetric = try c.decodeIfPresent(MenuBarMetric.self, forKey: .menuBarMetric) ?? d.menuBarMetric
        showSystemProcesses = try c.decodeIfPresent(Bool.self, forKey: .showSystemProcesses) ?? d.showSystemProcesses
        operatorLookup = try c.decodeIfPresent(Bool.self, forKey: .operatorLookup) ?? d.operatorLookup
        showInDock = try c.decodeIfPresent(Bool.self, forKey: .showInDock) ?? d.showInDock
        onboardingDone = try c.decodeIfPresent(Bool.self, forKey: .onboardingDone) ?? d.onboardingDone
    }
}

// MARK: - Consumi

/// Consumi giornalieri per app: giorno ("yyyy-MM-dd") -> chiave app -> contatore.
struct UsageStore: Codable {
    var days: [String: [String: ByteCounter]] = [:]
    /// Giorno -> operatore (ASN) -> app -> contatore.
    var byOperator: [String: [String: [String: ByteCounter]]] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        days = try c.decodeIfPresent([String: [String: ByteCounter]].self, forKey: .days) ?? [:]
        byOperator = try c.decodeIfPresent([String: [String: [String: ByteCounter]]].self, forKey: .byOperator) ?? [:]
    }

    /// Riscrive le chiavi delle app sommando i contatori di quelle che coincidono.
    mutating func remapApps(_ map: (String) -> String) {
        days = days.mapValues { Self.remap($0, map) }
        byOperator = byOperator.mapValues { $0.mapValues { Self.remap($0, map) } }
    }

    static func remap(_ apps: [String: ByteCounter], _ map: (String) -> String) -> [String: ByteCounter] {
        Dictionary(apps.map { (map($0.key), $0.value) }, uniquingKeysWith: +)
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date) -> String { dayFormatter.string(from: date) }

    /// Registra il consumo nel totale; se l'operatore è noto anche nel dettaglio per operatore.
    mutating func add(_ counter: ByteCounter, app: String, operatorID: String?, on date: Date = Date()) {
        let key = Self.dayKey(date)
        var day = days[key] ?? [:]
        day[app, default: ByteCounter()].add(counter)
        days[key] = day
        if let operatorID { addOperatorOnly(counter, app: app, operatorID: operatorID, dayKey: key) }
    }

    /// Solo il dettaglio per operatore (per il traffico tenuto da parte in attesa del rilevamento).
    mutating func addOperatorOnly(_ counter: ByteCounter, app: String, operatorID: String, dayKey: String) {
        var day = byOperator[dayKey] ?? [:]
        day[operatorID, default: [:]][app, default: ByteCounter()].add(counter)
        byOperator[dayKey] = day
    }

    /// App di un giorno, per tutti gli operatori (nil) o uno solo.
    func apps(dayKey: String, operatorID: String?) -> [String: ByteCounter] {
        guard let operatorID else { return days[dayKey] ?? [:] }
        return byOperator[dayKey]?[operatorID] ?? [:]
    }

    /// Totali per app tra due date (estremi inclusi, a livello di giorno).
    func totals(from start: Date, to end: Date, operatorID: String? = nil) -> [String: ByteCounter] {
        var result: [String: ByteCounter] = [:]
        for date in Self.days(from: start, to: end) {
            for (app, counter) in apps(dayKey: Self.dayKey(date), operatorID: operatorID) {
                result[app, default: ByteCounter()].add(counter)
            }
        }
        return result
    }

    /// Totali per operatore tra due date.
    func operatorTotals(from start: Date, to end: Date) -> [String: ByteCounter] {
        var result: [String: ByteCounter] = [:]
        for date in Self.days(from: start, to: end) {
            for (op, apps) in byOperator[Self.dayKey(date)] ?? [:] {
                result[op, default: ByteCounter()].add(apps.values.reduce(ByteCounter(), +))
            }
        }
        return result
    }

    /// Serie giornaliera (totale di tutte le app) tra due date.
    func daily(from start: Date, to end: Date, operatorID: String? = nil) -> [(date: Date, counter: ByteCounter)] {
        Self.days(from: start, to: end).map { date in
            let total = apps(dayKey: Self.dayKey(date), operatorID: operatorID).values.reduce(ByteCounter(), +)
            return (date, total)
        }
    }

    static func days(from start: Date, to end: Date) -> [Date] {
        let cal = Calendar.current
        var date = cal.startOfDay(for: start)
        let last = cal.startOfDay(for: end)
        var result: [Date] = []
        while date <= last, result.count < 1000 {
            result.append(date)
            guard let next = cal.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        return result
    }

    mutating func prune(olderThanDays count: Int = 400) {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -count, to: Date()) else { return }
        let cutoffKey = Self.dayKey(cutoff)
        days = days.filter { $0.key >= cutoffKey }
        byOperator = byOperator.filter { $0.key >= cutoffKey }
    }
}

/// Sessione: dall'ultima attivazione di DataLeash.
struct SessionUsage: Codable {
    var start: Date?
    var end: Date?
    var apps: [String: ByteCounter] = [:]

    var total: ByteCounter { apps.values.reduce(ByteCounter(), +) }
}

// MARK: - Periodi statistiche

enum StatsPeriod: String, CaseIterable, Identifiable {
    case session, today, week, month30, plan
    var id: String { rawValue }
    var label: String {
        switch self {
        case .session: return "Sessione"
        case .today: return "Oggi"
        case .week: return "7 giorni"
        case .month30: return "30 giorni"
        case .plan: return "Piano dati"
        }
    }
}

enum UsageFilter: String, CaseIterable, Identifiable {
    case all, on, off
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: return "Tutto"
        case .on: return "DataLeash accesa"
        case .off: return "DataLeash spenta"
        }
    }

    func apply(_ c: ByteCounter) -> ByteCounter {
        switch self {
        case .all: return c
        case .on: return c.onlyOn
        case .off: return c.onlyOff
        }
    }
}
