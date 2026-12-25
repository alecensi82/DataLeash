import Foundation
import SwiftUI
import os

/// Sezione "Rete di casa": dispositivi collegati alla rete locale e velocità totale letta dal router.
/// Lavora solo mentre la sezione è aperta (o ogni 15 minuti, se è attivo l'avviso per i dispositivi nuovi)
/// e mai sulle reti a consumo.
@MainActor
final class LANMonitor: ObservableObject {
    enum Problem: Equatable { case notPermitted, noNetwork }
    enum RouterState: Equatable { case unknown, available, unsupported }
    struct HouseRates: Equatable { let rateIn: Double; let rateOut: Double }

    @Published private(set) var devices: [LANDevice] = []
    @Published private(set) var scanning = false
    @Published private(set) var problem: Problem?
    @Published private(set) var lastScan: Date?
    /// Vero se l'utente ha già analizzato questa rete: solo allora l'analisi parte da sola.
    @Published private(set) var knownNetwork = false
    @Published private(set) var router: RouterState = .unknown
    @Published private(set) var routerName: String?
    @Published private(set) var house: HouseRates?
    @AppStorage("lanNotifyNew") var notifyNew = false

    /// (interfaccia fisica, analisi consentita)
    var environment: (() -> (interface: String, allowed: Bool))?
    var onNewDevice: ((LANDevice) -> Void)?

    private let bonjour = BonjourBrowser()
    private let client = RouterClient()
    private let log = Logger(subsystem: "DataLeash", category: "lan")
    private var networks: [String: LANNetwork] = [:]
    private var key: String?
    private var lan: LANInterface?
    private var service: RouterClient.Service?
    private var lastTotals: (RouterClient.Totals, Date)?
    private var visible = false
    private var loop: Task<Void, Never>?
    private var background: Timer?
    private var generation = 0
    private let file = AppModel.supportDirectory.appendingPathComponent("lan.json")

    init() {
        if let d = try? Data(contentsOf: file), let n = Coder.decode([String: LANNetwork].self, from: d) { networks = n }
    }

    func start() {
        background = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.notifyNew, !self.visible else { return }
                await self.identifyNetwork()
                if self.knownNetwork { await self.scan() }
            }
        }
    }

    // MARK: - Sezione aperta e chiusa

    func appear() {
        visible = true
        loop?.cancel()
        loop = Task { await run() }
    }

    func disappear() {
        visible = false
        loop?.cancel()
        loop = nil
        house = nil
        lastTotals = nil
        if !scanning { bonjour.stop() }
    }

    /// La rete è cambiata: ricomincia da quella nuova.
    func networkChanged() {
        generation += 1
        key = nil; lan = nil; service = nil; lastTotals = nil
        devices = []; house = nil; router = .unknown; routerName = nil; problem = nil; lastScan = nil; knownNetwork = false
        bonjour.reset()
        if visible { appear() }
    }

    private func run() async {
        await identifyNetwork()
        var tick = 0
        while !Task.isCancelled {
            if allowed && knownNetwork {
                if tick % 12 == 0 || tick == 2 { await scan() } else if tick % 2 == 0 { await refreshLatency() }
                await refreshHouse()
            }
            tick += 1
            try? await Task.sleep(for: .seconds(5))
        }
    }

    var allowed: Bool { environment?().allowed ?? false }

    /// Riconosce la rete senza interrogare i dispositivi.
    private func identifyNetwork() async {
        guard allowed, let name = environment?().interface, !name.isEmpty else { return }
        let g = generation
        let lan = await Task.detached { LANScanner.interface(named: name) }.value
        guard g == generation else { return }
        self.lan = lan
        guard let k = lan?.signature else { problem = .noNetwork; return }
        problem = nil
        select(k)
    }

    private func select(_ k: String) {
        guard k != key else { return }
        key = k
        knownNetwork = networks[k] != nil
        lastScan = networks[k]?.lastScan
        // Finché non finisce l'analisi non si sa chi è collegato.
        devices = (networks[k]?.devices ?? []).map { var d = $0; d.latency = nil; return d }
    }

    // MARK: - Analisi

    func scanNow() {
        Task {
            await identifyNetwork()
            await scan()
            await refreshHouse()
        }
    }

    /// L'analisi va sempre fino in fondo: se si interrompesse uscendo dalla sezione, le richieste al router
    /// fallirebbero e verrebbero salvati dati incompleti.
    private func scan() async {
        await Task { await performScan() }.value
    }

    private func performScan() async {
        guard !scanning, allowed, let lan, let key else { return }
        let g = generation
        scanning = true
        defer { scanning = false; if !visible { bonjour.stop() } }
        bonjour.start()

        let upnp = Task.detached { LANScanner.upnpLocations(lan) }
        let replies: [String: Double]
        do {
            replies = try await Task.detached {
                var replies = try LANScanner.ping(lan.hosts, on: lan, rounds: 2, wait: 0.9)
                // Tempo di risposta misurato a parte, con la rete tranquilla.
                replies.merge(try LANScanner.ping(Array(replies.keys), on: lan, rounds: 3, wait: 0.4)) { $1 }
                return replies
            }.value
        } catch {
            _ = await upnp.value
            guard g == generation else { return }
            problem = .notPermitted
            log.error("Accesso alla rete locale negato")
            return
        }
        var table: [String: RouterClient.Host] = [:]
        if let gw = lan.gateway {
            for h in await client.hosts(router: gw) where !h.ip.isEmpty && table[h.ip]?.active != true { table[h.ip] = h }
        }
        // I telefoni in standby non rispondono: per loro vale ciò che dicono il router o Bonjour.
        let announced = bonjour.info.keys.filter { table.isEmpty || table[$0]?.active == true }
        // Le altre interfacce di questo Mac non sono dispositivi a parte.
        let present = Set(replies.keys).union(table.values.filter(\.active).map(\.ip)).union(announced).subtracting(LANScanner.ownAddresses()).union([lan.ip])
        let names = await Task.detached { lan.gateway.map { LANScanner.routerNames(Array(present), gateway: $0) } ?? [:] }.value
        var descriptions: [String: RouterClient.Description] = [:]
        var foundService: RouterClient.Service?
        let locationsByHost = await upnp.value
        await withTaskGroup(of: (String, (RouterClient.Description, RouterClient.Service?)?).self) { group in
            for (ip, locations) in locationsByHost {
                for l in locations.sorted() { group.addTask { [client] in (ip, await client.describe(l)) } }
            }
            for await (ip, result) in group {
                guard let (d, s) = result else { continue }
                if ip == lan.gateway, let s {
                    // La pagina che misura il traffico è quella che descrive il router vero e proprio.
                    foundService = s
                    descriptions[ip] = d
                } else if descriptions[ip]?.name == nil {
                    descriptions[ip] = d
                }
            }
        }
        guard g == generation else { return }
        problem = nil

        if let s = foundService { service = s; router = .available } else if service == nil { router = .unsupported }
        if let gw = lan.gateway, let d = descriptions[gw] { routerName = d.model ?? d.name.map(LANIdentifier.cleanName) }
        merge(lan: lan, key: key, present: present, replies: replies, table: table, names: names, descriptions: descriptions)
        log.notice("Analisi: \(present.count, privacy: .public) indirizzi, \(replies.count, privacy: .public) risposte, \(names.count, privacy: .public) nomi, \(descriptions.count, privacy: .public) UPnP, \(table.count, privacy: .public) dal router, \(self.bonjour.info.count, privacy: .public) Bonjour, router \(self.service == nil ? "senza" : "con", privacy: .public) contatori")
    }

    private func merge(lan: LANInterface, key: String, present: Set<String>, replies: [String: Double], table: [String: RouterClient.Host],
                       names: [String: [String]], descriptions: [String: RouterClient.Description]) {
        let first = networks[key] == nil
        var known = Dictionary(uniqueKeysWithValues: (networks[key]?.devices ?? []).map { ($0.id, $0) })
        for id in known.keys { known[id]?.online = false; known[id]?.latency = nil }
        let now = Date()
        var new: [LANDevice] = []
        // Se il router non risponde mancano gli indirizzi fisici: vale l'ultimo dispositivo visto a quell'indirizzo.
        let lastAt = Dictionary(known.values.filter { $0.mac != nil }.map { ($0.ip, $0) }) { $0.lastSeen > $1.lastSeen ? $0 : $1 }
        // Il router per primo: se ha più indirizzi resta quello principale.
        for ip in present.sorted(by: { ($0 != lan.gateway ? 1 : 0, LANScanner.number($0)) < ($1 != lan.gateway ? 1 : 0, LANScanner.number($1)) }) {
            let mac = ip == lan.ip ? lan.mac : table.isEmpty ? lastAt[ip]?.mac : table[ip]?.mac
            let id = mac ?? ip
            if known[id]?.online == true { continue }
            var d = known[id] ?? LANDevice(id: id, ip: ip)
            var isNew = known[id] == nil
            // Prima era conosciuto solo per IP: conserva nome scelto e data, ed evita il doppione.
            if mac != nil, let old = known.removeValue(forKey: ip) {
                d.customName = d.customName ?? old.customName
                d.firstSeen = min(d.firstSeen, old.firstSeen)
                isNew = false
            }
            let b = bonjour.info[ip], u = descriptions[ip]
            let hostNames = (names[ip] ?? []) + (table[ip].map { [$0.name] } ?? [])
            d.ip = ip
            d.mac = mac
            d.online = true
            d.lastSeen = now
            d.latency = ip == lan.ip ? nil : replies[ip]
            d.isThisMac = ip == lan.ip
            d.wifi = table[ip]?.wifi ?? (table.isEmpty ? d.wifi : nil)
            d.vendor = LANIdentifier.vendor(mac: mac) ?? LANIdentifier.cleanVendor(u?.manufacturer) ?? d.vendor
            if d.isThisMac {
                d.autoName = Host.current().localizedName ?? "Questo Mac"
                d.vendor = "Apple"
                d.kind = .computer
            } else {
                d.model = u?.model ?? b?.model ?? d.model
                d.autoName = b.flatMap(LANIdentifier.bonjourName) ?? u?.name.map(LANIdentifier.cleanName) ?? LANIdentifier.hostName(hostNames) ?? d.autoName
                if ip == lan.gateway, let n = u?.model ?? u?.name.map(LANIdentifier.cleanName) { d.autoName = n }
                let k = ip == lan.gateway ? .router
                    : LANIdentifier.kind(name: ([d.autoName] + hostNames).compactMap { $0 }.joined(separator: " "),
                                         model: d.model, vendor: d.vendor, services: b?.services ?? [])
                if k != .unknown { d.kind = k }
            }
            known[id] = d
            if isNew { new.append(d) }
        }
        // I dispositivi non visti da due mesi escono dall'elenco, a meno che abbiano un nome scelto dall'utente.
        let list = known.values.filter { $0.online || $0.customName != nil || now.timeIntervalSince($0.lastSeen) < 60 * 86400 }
        networks[key] = LANNetwork(devices: Array(list), lastScan: now)
        devices = Array(list)
        lastScan = now
        knownNetwork = true
        save()
        if notifyNew && !first { new.forEach { onNewDevice?($0) } }
    }

    private func refreshLatency() async {
        guard !scanning, let lan else { return }
        let g = generation
        let hosts = devices.filter { $0.online && !$0.isThisMac }.map(\.ip)
        guard !hosts.isEmpty, let r = try? await Task.detached(operation: { try LANScanner.ping(hosts, on: lan, rounds: 3, wait: 0.4) }).value,
              g == generation, !scanning else { return }
        // Un singolo giro senza risposta non basta per dire che un dispositivo è lento o assente.
        for i in devices.indices { if let ms = r[devices[i].ip] { devices[i].latency = ms } }
    }

    private func refreshHouse() async {
        guard visible, let service else { return }
        let g = generation
        guard let t = await client.totals(service) else { return }
        guard g == generation, visible else { return }
        let now = Date()
        if let i = t.rateIn, let o = t.rateOut {
            house = HouseRates(rateIn: i, rateOut: o)
        } else if let (old, date) = lastTotals, t.bytesIn >= old.bytesIn, t.bytesOut >= old.bytesOut {
            let dt = max(now.timeIntervalSince(date), 1)
            house = HouseRates(rateIn: Double(t.bytesIn - old.bytesIn) / dt, rateOut: Double(t.bytesOut - old.bytesOut) / dt)
        }
        lastTotals = (t, now)
    }

    // MARK: - Modifiche dell'utente

    func rename(_ id: String, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        update(id) { $0.customName = n.isEmpty ? nil : n }
    }

    func forget(_ id: String) {
        guard let key else { return }
        devices.removeAll { $0.id == id }
        networks[key]?.devices.removeAll { $0.id == id }
        save()
    }

    private func update(_ id: String, _ change: (inout LANDevice) -> Void) {
        guard let key else { return }
        if let i = devices.firstIndex(where: { $0.id == id }) { change(&devices[i]) }
        if let i = networks[key]?.devices.firstIndex(where: { $0.id == id }) { change(&networks[key]!.devices[i]) }
        save()
    }

    private func save() {
        let data = Coder.encode(networks), file = file
        DispatchQueue.global(qos: .utility).async { try? data.write(to: file, options: .atomic) }
    }

    #if SNAPSHOT
    func loadForSnapshot(_ list: [LANDevice], house: HouseRates?, problem: Problem? = nil, known: Bool = true) {
        devices = list; self.house = house; self.problem = problem; knownNetwork = known; lastScan = Date()
        router = house == nil ? .unsupported : .available; routerName = "FRITZ!Box 7690"
    }
    #endif
}
