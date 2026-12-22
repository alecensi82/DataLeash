import Foundation

enum LANDeviceKind: String, Codable, CaseIterable {
    case router, computer, phone, tablet, tv, speaker, nas, printer, console, watch, camera, light, plug, smartHome, unknown

    var label: String {
        switch self {
        case .router: return "Router"
        case .computer: return "Computer"
        case .phone: return "Telefono"
        case .tablet: return "Tablet"
        case .tv: return "TV"
        case .speaker: return "Altoparlante"
        case .nas: return "NAS"
        case .printer: return "Stampante"
        case .console: return "Console"
        case .watch: return "Orologio"
        case .camera: return "Videocamera"
        case .light: return "Luce"
        case .plug: return "Presa"
        case .smartHome: return "Domotica"
        case .unknown: return "Dispositivo"
        }
    }

    var symbol: String {
        switch self {
        case .router: return "wifi.router"
        case .computer: return "desktopcomputer"
        case .phone: return "iphone"
        case .tablet: return "ipad"
        case .tv: return "tv"
        case .speaker: return "hifispeaker"
        case .nas: return "externaldrive.connected.to.line.below"
        case .printer: return "printer"
        case .console: return "gamecontroller"
        case .watch: return "applewatch"
        case .camera: return "video"
        case .light: return "lightbulb"
        case .plug: return "powerplug"
        case .smartHome: return "house"
        case .unknown: return "questionmark.circle"
        }
    }
}

struct LANDevice: Codable, Identifiable, Equatable {
    /// Indirizzo fisico, oppure l'IP se non si conosce.
    let id: String
    var ip: String
    var mac: String?
    var autoName: String?
    var customName: String?
    var vendor: String?
    var model: String?
    var kind: LANDeviceKind = .unknown
    var firstSeen = Date()
    var lastSeen = Date()
    var online = true
    var latency: Double?
    /// Wi-Fi o cavo, se il router lo dice.
    var wifi: Bool?
    var isThisMac = false

    var name: String {
        if let customName, !customName.isEmpty { return customName }
        if let autoName { return autoName }
        if kind != .unknown { return vendor.map { "\(kind.label) \($0)" } ?? kind.label }
        return vendor.map { "Dispositivo \($0)" } ?? "Dispositivo sconosciuto"
    }

    /// Tipo, produttore e modello, senza ripetere ciò che è già nel nome.
    var detail: String {
        var parts = isThisMac ? ["Questo Mac"] : [kind.label]
        for p in [vendor, model].compactMap({ $0 }) where !name.localizedCaseInsensitiveContains(p) && !parts.contains(where: { $0.localizedCaseInsensitiveContains(p) }) {
            parts.append(p)
        }
        if isPrivateAddress && vendor == nil { parts.append("indirizzo privato") }
        return parts.joined(separator: " · ")
    }

    /// Indirizzo fisico casuale: lo usano telefoni e tablet per non farsi riconoscere.
    var isPrivateAddress: Bool {
        guard let mac, let first = UInt8(mac.prefix(2), radix: 16) else { return false }
        return first & 2 != 0
    }
}

struct LANNetwork: Codable {
    var devices: [LANDevice] = []
    var lastScan: Date?
}

/// Riconosce nome, tipo e produttore da ciò che il dispositivo dice di sé.
enum LANIdentifier {
    /// Prefissi degli indirizzi fisici più comuni nelle case. L'elenco completo (IEEE) ne ha decine di migliaia.
    private static let vendors: [(String, [String])] = [
        ("AVM", ["34e1a9", "3ca62f", "c80e14", "3810d5", "dc396f", "e0286d", "2c91ab", "444e6d", "989bcb"]),
        ("Synology", ["001132", "9009d0"]),
        ("QNAP", ["00089b", "245ebe"]),
        ("Raspberry Pi", ["b827eb", "dca632", "e45f01", "d83add"]),
        ("Philips Hue", ["001788", "ecb5fa"]),
        ("Sonos", ["000e58", "5caafd", "949f3e", "b8e937", "7828ca"]),
        ("Espressif", ["8caab5", "240ac4", "30aea4", "a4cf12", "84f3eb"]),
        ("Tuya", ["a09208", "68572d"]),
        ("Xiaomi", ["286c07", "7811dc", "34ce00", "640980"]),
        ("TP-Link", ["84d81b", "28ee52", "ac15a2", "403f8c", "50c7bf"]),
        ("Amazon", ["440049", "4c1744", "0812a5", "68b691", "5c415a", "44650d", "fc65de"]),
        ("Google", ["3c5ab4", "f4f5d8", "546009"]),
        ("Sony", ["00e421", "143fa6"]),
        ("Apple", ["f0b3ec"]),
    ]

    static func vendor(mac: String?) -> String? {
        guard let mac else { return nil }
        let prefix = mac.replacingOccurrences(of: ":", with: "").prefix(6)
        return vendors.first { $0.1.contains(String(prefix)) }?.0
    }

    static func cleanVendor(_ v: String?) -> String? {
        guard let v else { return nil }
        for known in vendors.map(\.0) + ["Samsung", "LG", "Philips", "HP", "Epson", "Canon", "Brother"]
        where v.range(of: "\\b\(known)\\b", options: [.regularExpression, .caseInsensitive]) != nil { return known }
        return v
    }

    private static let genericNames = [
        "^(android|linux|none|unknown|wlan|eth|localhost|host|espressif|esp)[-_]?[0-9a-f]*$",
        "^(pc|dispositivo|device)?[-_]?[0-9]+([-_][0-9]+)*$",
        "^[0-9a-f]{8,}$",
        "^(amazon-|[0-9a-f]{8}-[0-9a-f]{4})",
    ]

    /// Nome assegnato dal router, se dice qualcosa: scarta "android-5", "none-2", "wlan0" e simili.
    static func hostName(_ names: [String]) -> String? {
        let hosts: [String] = names.map { $0.components(separatedBy: ".")[0] }
        let useful = hosts.filter { host in
            !host.isEmpty && !genericNames.contains { host.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
        }
        guard let best = useful.max(by: { $0.count < $1.count }) else { return nil }
        return best.replacingOccurrences(of: "[-_]miio[0-9]+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "-", with: " ")
    }

    /// "InternetGatewayDeviceV2 - FRITZ!Box 7690" -> "FRITZ!Box 7690"
    static func cleanName(_ n: String) -> String {
        n.replacingOccurrences(of: "^InternetGatewayDevice(V2)? - ", with: "", options: .regularExpression)
    }

    static func bonjourName(_ info: BonjourBrowser.Info) -> String? {
        for type in ["_googlecast", "_airplay", "_raop", "_companion-link", "_androidtvremote2", "_smb", "_ipp", "_printer", "_hue", "_hap", "_workstation"] {
            guard let n = info.names[type], n.range(of: "^[0-9A-Fa-f:-]{8,}$", options: .regularExpression) == nil,
                  n.range(of: "[0-9a-fA-F]{20,}", options: .regularExpression) == nil else { continue }
            return n
        }
        return nil
    }

    static func kind(name: String, model: String?, vendor: String?, services: Set<String>) -> LANDeviceKind {
        let text = "\(name) \(model ?? "") \(vendor ?? "")".lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.range(of: "\\b\($0)", options: .regularExpression) != nil } }
        if has("fritz!box", "router") { return .router }
        if has("iphone", "galaxy", "pixel", "redmi", "smartphone") { return .phone }
        if has("ipad", "tablet") { return .tablet }
        if has("apple watch", "watch") { return .watch }
        if has("playstation", "ps4", "ps5", "xbox", "nintendo") { return .console }
        if has("synology", "diskstation", "qnap", "nas[0-9]*\\b", "ds[0-9]{3}") { return .nas }
        if services.contains("_ipp") || services.contains("_printer") || has("printer", "stampante", "laserjet", "epson", "brother") { return .printer }
        if has("mac ?studio", "macbook", "mac ?mini", "imac", "mac ?pro", "mac[0-9]+,", "desktop", "laptop", "windows", "pc\\b") { return .computer }
        if has("camera", "ipcam", "videocamera", "tapo[ _-]?c[0-9]", "doorbell", "c[0-9]{3}\\b") { return .camera }
        if has("plug", "smart ?plug", "presa", "socket") { return .plug }
        if has("light", "lamp", "luce", "bulb", "yeelink", "hue\\b") { return .light }
        if has("sonos", "homepod", "audioaccessory", "echo\\b", "soundbar", "speaker", "nest mini", "google home") { return .speaker }
        if services.contains("_androidtvremote2") || has("tv\\b", "lgweb", "webos", "bravia", "chromecast", "appletv", "fire ?tv", "aft[a-z]") { return .tv }
        if services.contains("_amzn-wplay") { return .tv }
        if has("tuya", "ty-?wr", "ty wr", "espressif", "shelly", "tasmota", "xiaomi", "philips hue", "tapo", "kasa") { return .smartHome }
        if services.contains("_hap") { return .smartHome }
        if services.contains("_raop") || services.contains("_spotify-connect") { return .speaker }
        return .unknown
    }
}
