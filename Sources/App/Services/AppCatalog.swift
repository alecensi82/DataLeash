import AppKit
import Security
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
        "assistantd": "Siri (servizio)",
        "identityservicesd": "iMessage e FaceTime",
        "rapportd": "Continuity",
        "locationd": "Localizzazione",
        "searchpartyuseragent": "Dov'è",
        "syncdefaultsd": "Preferenze iCloud",
        "helpd": "Aiuto di macOS",
        "com.apple.Safari.SafeBrowsing": "Safari (navigazione sicura)",
        "networkserviceproxy": "Relay privato iCloud",
        "amsaccountsd": "Account Apple (acquisti)",
        "swcd": "Link associati alle app",
        "usbmuxd": "Collegamento iPhone e iPad",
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

    /// Processi riconoscibili dal percorso: nome e, se c'è, l'app da cui prendere l'icona.
    private let vendors: [(match: String, name: String, app: String?)] = [
        ("/Backblaze.bzpkg/", "Backblaze", "/Applications/Backblaze.app"),
        ("/Adobe Desktop Common/", "Adobe", "/Applications/Utilities/Adobe Creative Cloud/ACC/Creative Cloud.app"),
        ("/AppStoreDaemon.framework/", "App Store", "/System/Applications/App Store.app"),
        ("/WebKit.framework/", "WebKit (contenuti web)", "/Applications/Safari.app"),
        ("/PhotoAnalysis.framework/", "Analisi Foto", "/System/Applications/Photos.app"),
        ("/HelpData.framework/", "Aiuto di macOS", nil),
        ("/DataAccess.framework/", "Account e calendari", "/System/Applications/Calendar.app"),
        ("/AddressBook.framework/", "Contatti (sincronizzazione)", "/System/Applications/Contacts.app"),
    ]

    private var paths: [String: String] = [:]

    func setPath(_ path: String, for key: String) {
        guard paths[key] != path else { return }
        paths[key] = path
        icons[key] = nil
    }

    /// Percorso reale su disco, se l'app esiste ancora.
    func path(for key: String) -> String? {
        let p = paths[key] ?? key
        return p.hasPrefix("/") && FileManager.default.fileExists(atPath: p) ? p : nil
    }

    func displayName(for key: String, path: String? = nil, fallback: String) -> String {
        if key == AppKey.simulatorSystem { return "Simulatore iOS (sistema)" }
        if key == DLConstants.unknownAppKey { return "Processo non identificato" }
        if let cached = names[key] { return cached }
        let name: String
        if key.hasPrefix(AppKey.simulatorPrefix) {
            name = "\(AppKey.fallbackName(key)) (Simulatore)"
        } else if let vendor = vendors.first(where: { key.contains($0.match) }) {
            let last = AppKey.fallbackName(key)
            switch vendor.name {
            case "Adobe": name = last.localizedCaseInsensitiveContains("adobe") ? last : "Adobe \(last)"
            case "App Store": name = last == "appstored" ? "App Store (servizio)" : "App Store (\(last))"
            default: name = vendor.name
            }
        } else if key.hasSuffix(".app") {
            guard let real = path ?? self.path(for: key), let bundle = Bundle(path: real) else {
                return AppKey.fallbackName(key)
            }
            name = Self.localizedName(in: real)
                ?? bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                ?? bundle.infoDictionary?["CFBundleDisplayName"] as? String
                ?? bundle.infoDictionary?["CFBundleName"] as? String
                ?? AppKey.fallbackName(key)
        } else if key.hasPrefix("/") {
            let last = AppKey.fallbackName(key)
            name = systemNames[(key as NSString).lastPathComponent] ?? systemNames[last] ?? last
        } else {
            name = fallback
        }
        names[key] = name
        return name
    }

    /// Nome nella lingua del Mac: Bundle userebbe la lingua di DataLeash.
    private static func localizedName(in app: String) -> String? {
        let resources = app + "/Contents/Resources/"
        let table = NSDictionary(contentsOfFile: resources + "InfoPlist.loctable")
        for language in Locale.preferredLanguages.prefix(1) {
            let code = String(language.prefix { $0 != "-" })
            let strings = table?[code] as? [String: Any]
                ?? NSDictionary(contentsOfFile: resources + code + ".lproj/InfoPlist.strings") as? [String: Any]
            if let name = (strings?["CFBundleDisplayName"] ?? strings?["CFBundleName"]) as? String, !name.isEmpty { return name }
        }
        return nil
    }

    func icon(for key: String) -> NSImage {
        if let cached = icons[key] { return cached }
        let image = makeIcon(for: key)
        icons[key] = image
        return image
    }

    private func makeIcon(for key: String) -> NSImage {
        let fm = FileManager.default
        if key.hasPrefix(AppKey.simulatorPrefix) {
            if let real = path(for: key),
               let file = (try? fm.contentsOfDirectory(atPath: real))?.filter({ $0.hasPrefix("AppIcon") && $0.hasSuffix(".png") }).sorted().first,
               let icon = NSImage(contentsOfFile: real + "/" + file) {
                return Self.rounded(icon)
            }
            return Self.tile("iphone")
        }
        if let vendor = vendors.first(where: { key.contains($0.match) }), let app = vendor.app, fm.fileExists(atPath: app) {
            return NSWorkspace.shared.icon(forFile: app)
        }
        if key.hasSuffix(".app"), let real = path(for: key) {
            let info = Bundle(path: real)?.infoDictionary
            if info?["CFBundleIconFile"] == nil, info?["CFBundleIconName"] == nil, info?["CFBundleIcons"] == nil {
                return Self.tile("terminal.fill")
            }
            return NSWorkspace.shared.icon(forFile: real)
        }
        if key == DLConstants.unknownAppKey { return Self.tile("questionmark") }
        if key.hasSuffix(".app") { return Self.tile("app.dashed") }
        return Self.tile(Self.isApple(key) ? "gearshape.fill" : "terminal.fill")
    }

    static func isApple(_ key: String) -> Bool {
        ["/System/", "/usr/libexec/", "/usr/sbin/", "/usr/bin/", "/sbin/", "/bin/", "/Library/Apple/"].contains { key.hasPrefix($0) }
    }

    /// Servizi di sistema, da tenere separati dalle app scelte dall'utente.
    static func isService(_ key: String) -> Bool {
        if key == AppKey.simulatorSystem || key == DLConstants.unknownAppKey { return true }
        return isApple(key) && !key.hasPrefix("/System/Applications/")
    }

    /// Icona neutra per i processi senza un'icona propria.
    private static func tile(_ symbol: String) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            let r = rect.insetBy(dx: 6, dy: 6)
            NSGradient(starting: NSColor(white: 0.62, alpha: 1), ending: NSColor(white: 0.44, alpha: 1))?
                .draw(in: NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12), angle: -90)
            let config = NSImage.SymbolConfiguration(pointSize: 26, weight: .medium)
                .applying(.init(paletteColors: [.white]))
            if let s = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                s.draw(in: NSRect(x: r.midX - s.size.width / 2, y: r.midY - s.size.height / 2, width: s.size.width, height: s.size.height))
            }
            return true
        }
    }

    private static func rounded(_ icon: NSImage) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            let r = rect.insetBy(dx: 6, dy: 6)
            NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12).addClip()
            icon.draw(in: r)
            return true
        }
    }

    /// Stessa app in due cartelle: firma valida, stesso team e stesso identificativo.
    static func sameSignedApp(_ a: String, _ b: String) -> Bool {
        guard let x = signature(a), let y = signature(b) else { return false }
        return x == y
    }

    private static func signature(_ path: String) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSBasicValidateOnly), nil) == errSecSuccess else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any],
              let team = dict[kSecCodeInfoTeamIdentifier as String] as? String,
              let id = dict[kSecCodeInfoIdentifier as String] as? String else { return nil }
        return team + "/" + id
    }
}

enum Bytes {
    static func format(_ value: Int64) -> String { short(value) }

    /// Formato unico per le quantità, uguale nel pannello, nella finestra e nelle notifiche.
    static func short(_ value: Int64) -> String {
        let v = Double(value)
        if v < 1_000 { return "\(value) B" }
        if v < 1_000_000 { return String(format: "%.0f KB", locale: .current, v / 1_000) }
        if v < 1_000_000_000 { return String(format: v < 10_000_000 ? "%.1f MB" : "%.0f MB", locale: .current, v / 1_000_000) }
        let (n, unit) = v < 1_000_000_000_000 ? (v / 1_000_000_000, "GB") : (v / 1_000_000_000_000, "TB")
        // Un valore tondo, come un limite di 120 GB, si legge meglio senza decimali.
        let whole = (n * 100).rounded().truncatingRemainder(dividingBy: 100) == 0
        return String(format: whole ? "%.0f %@" : "%.2f %@", locale: .current, n, unit)
    }

    /// Velocità in byte/s, es. "1.2 MB/s".
    static func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond < 1 { return "0 KB/s" }
        return short(Int64(bytesPerSecond)) + "/s"
    }

    /// Velocità compatta per la barra dei menu, es. "1.2M".
    static func rateShort(_ v: Double) -> String {
        if v < 1_000 { return "0K" }
        if v < 1_000_000 { return String(format: "%.0fK", locale: .current, v / 1_000) }
        return String(format: v < 10_000_000 ? "%.1fM" : "%.0fM", locale: .current, v / 1_000_000)
    }

    /// Megabit al secondo, l'unità usata dagli operatori.
    static func mbps(_ v: Double) -> String {
        String(format: v < 10 ? "%.1f" : "%.0f", locale: .current, v)
    }
}
