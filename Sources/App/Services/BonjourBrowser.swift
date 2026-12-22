import Foundation

/// Raccoglie ciò che i dispositivi annunciano via Bonjour (nome, modello, servizi). Da usare sul thread principale.
final class BonjourBrowser: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    struct Info { var names: [String: String] = [:]; var model: String?; var services: Set<String> = [] }

    /// Vanno elencati anche in NSBonjourServices (Info-App.plist).
    static let types = ["_airplay._tcp.", "_raop._tcp.", "_googlecast._tcp.", "_companion-link._tcp.", "_androidtvremote2._tcp.",
                        "_hap._tcp.", "_smb._tcp.", "_ipp._tcp.", "_printer._tcp.", "_spotify-connect._tcp.", "_amzn-wplay._tcp.",
                        "_sonos._tcp.", "_hue._tcp.", "_workstation._tcp.", "_http._tcp."]

    private(set) var info: [String: Info] = [:]
    private var browsers: [NetServiceBrowser] = []
    private var services: Set<NetService> = []

    func start() {
        guard browsers.isEmpty else { return }
        for type in Self.types {
            let b = NetServiceBrowser()
            b.delegate = self
            b.searchForServices(ofType: type, inDomain: "local.")
            browsers.append(b)
        }
    }

    func stop() {
        browsers.forEach { $0.stop() }
        services.forEach { $0.stop(); $0.delegate = nil }
        browsers = []
        services = []
    }

    func reset() { stop(); info = [:] }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        service.delegate = self
        services.insert(service)
        service.resolve(withTimeout: 6)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        services.remove(service)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        let txt = sender.txtRecordData().map(NetService.dictionary(fromTXTRecord:)) ?? [:]
        func value(_ key: String) -> String? {
            txt[key].flatMap { String(data: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        let type = sender.type.components(separatedBy: ".")[0]
        for data in sender.addresses ?? [] {
            guard data.count >= MemoryLayout<sockaddr_in>.size else { continue }
            let sin = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
            guard sin.sin_family == sa_family_t(AF_INET) else { continue }
            let ip = LANScanner.string(UInt32(bigEndian: sin.sin_addr.s_addr))
            var i = info[ip] ?? Info()
            i.services.insert(type)
            // Gli altoparlanti AirPlay si annunciano come "indirizzo@nome".
            let instance = type == "_raop" ? (sender.name.components(separatedBy: "@").last ?? sender.name) : sender.name
            i.names[type] = value("fn") ?? instance
            // In "_raop" il campo "md" non è il modello.
            if let m = value("model") ?? value("am") ?? (type == "_raop" ? nil : value("md")) ?? value("ty") ?? value("rpMd") { i.model = m }
            info[ip] = i
        }
    }
}
