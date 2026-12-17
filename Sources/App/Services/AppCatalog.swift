import AppKit
import UniformTypeIdentifiers

/// Nomi leggibili e icone per le chiavi app usate dal filtro.
final class AppCatalog {
    static let shared = AppCatalog()

    private var icons: [String: NSImage] = [:]
    private var names: [String: String] = [:]

    /// Nomi in italiano per i processi di sistema più comuni.
    private let systemNames: [String: String] = [
        "mDNSResponder": "DNS (mDNSResponder)",
        "softwareupdated": "Aggiornamento software",
        "nsurlsessiond": "Download in background",
        "cloudd": "iCloud",
        "bird": "iCloud Drive",
        "apsd": "Notifiche push Apple",
        "trustd": "Verifica certificati",
        "akd": "Account Apple",
        "mobileassetd": "Risorse di sistema",
        "timed": "Ora di rete",
        "storedownloadd": "Download App Store",
        "photoanalysisd": "Analisi Foto",
        "cloudphotod": "Foto di iCloud",
        "parsecd": "Suggerimenti Siri e Spotlight",
        "assistantd": "Siri",
        "identityservicesd": "iMessage e FaceTime",
        "rapportd": "Continuity",
        "locationd": "Localizzazione",
        "com.apple.WebKit.Networking": "WebKit (rete)",
        "nehelper": "Network Extension",
        "syspolicyd": "Controllo app (Gatekeeper)",
        "ocspd": "Verifica certificati (OCSP)",
        "remindd": "Promemoria",
        "CalendarAgent": "Calendario",
        "accountsd": "Account Internet",
        "itunescloudd": "Musica (iCloud)",
        "ReportCrash": "Rapporti di arresto anomalo",
        "SubmitDiagInfo": "Dati di diagnostica",
        "netbiosd": "NetBIOS",
        "curl": "curl",
    ]

    func displayName(for key: String, fallback: String) -> String {
        if let cached = names[key] { return cached }
        let name: String
        if key.hasSuffix(".app") {
            let bundle = Bundle(path: key)
            name = bundle?.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                ?? bundle?.infoDictionary?["CFBundleDisplayName"] as? String
                ?? bundle?.infoDictionary?["CFBundleName"] as? String
                ?? ((key as NSString).lastPathComponent as NSString).deletingPathExtension
        } else if key.hasPrefix("/") {
            let last = (key as NSString).lastPathComponent
            name = systemNames[last] ?? last
        } else {
            name = fallback
        }
        names[key] = name
        return name
    }

    func icon(for key: String) -> NSImage {
        if let cached = icons[key] { return cached }
        let image: NSImage
        if key.hasSuffix(".app"), FileManager.default.fileExists(atPath: key) {
            image = NSWorkspace.shared.icon(forFile: key)
        } else if key.hasPrefix("/") {
            image = NSWorkspace.shared.icon(for: .unixExecutable)
        } else {
            image = NSImage(systemSymbolName: "questionmark.app.dashed", accessibilityDescription: nil) ?? NSImage()
        }
        image.size = NSSize(width: 32, height: 32)
        icons[key] = image
        return image
    }

    func isSystemProcess(_ key: String) -> Bool {
        !key.hasSuffix(".app")
    }
}

enum Bytes {
    private static let formatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        return f
    }()

    static func format(_ value: Int64) -> String {
        formatter.string(fromByteCount: value)
    }

    /// Formato compatto per la barra dei menu.
    static func short(_ value: Int64) -> String {
        let v = Double(value)
        if v < 1_000 { return "\(value) B" }
        if v < 1_000_000 { return String(format: "%.0f KB", v / 1_000) }
        if v < 1_000_000_000 { return String(format: v < 10_000_000 ? "%.1f MB" : "%.0f MB", v / 1_000_000) }
        return String(format: "%.2f GB", v / 1_000_000_000)
    }

    /// Velocità in byte/s, es. "1.2 MB/s".
    static func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond < 1 { return "0 KB/s" }
        return short(Int64(bytesPerSecond)) + "/s"
    }

    /// Velocità compatta per la barra dei menu, es. "1.2M".
    static func rateShort(_ v: Double) -> String {
        if v < 1_000 { return "0K" }
        if v < 1_000_000 { return String(format: "%.0fK", v / 1_000) }
        return String(format: v < 10_000_000 ? "%.1fM" : "%.0fM", v / 1_000_000)
    }

    /// Megabit al secondo, l'unità usata dagli operatori.
    static func mbps(_ v: Double) -> String {
        String(format: v < 10 ? "%.1f" : "%.0f", v)
    }
}
