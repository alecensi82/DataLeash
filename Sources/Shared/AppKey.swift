import Foundation

/// Chiave stabile di un'app a partire dal suo percorso.
/// Le cartelle che cambiano a ogni aggiornamento (versioni, hash, UUID) diventano "*":
/// così regole e consumi non si perdono e l'elenco non si riempie di doppioni.
enum AppKey {
    static let simulatorPrefix = "simulator:"
    static let simulatorSystem = "simulator:system"

    static func canonical(_ path: String) -> String {
        guard path.hasPrefix("/") else { return path }

        if path.contains("/CoreSimulator/") {
            // App in prova nel Simulatore iOS: una voce per app. Processi di sistema del Simulatore: una sola voce.
            if path.contains("/data/Containers/"),
               let app = path.split(separator: "/").first(where: { $0.hasSuffix(".app") }) {
                return simulatorPrefix + app
            }
            return simulatorSystem
        }

        var parts = path.replacingOccurrences(of: "/Cryptexes/Incoming/", with: "/Cryptexes/")
            .components(separatedBy: "/")
        for i in parts.indices where isVolatile(parts[i]) { parts[i] = "*" }
        return parts.joined(separator: "/")
    }

    /// Nome leggibile dell'ultimo elemento utile del percorso.
    static func fallbackName(_ path: String) -> String {
        let last = canonical(path).split(whereSeparator: { $0 == "/" || $0 == ":" }).last { $0 != "*" && $0 != "versions" }
        return ((last.map(String.init) ?? path) as NSString).deletingPathExtension
    }

    private static let volatile: [NSRegularExpression] = [
        "^v?[0-9]+(\\.[0-9]+)+([-_+][A-Za-z0-9.]+)?$",            // 2.1.354, v20.1.0, 1.2.0-beta
        "^(?=.*[0-9])[0-9a-f]{8,64}$",                             // b8afcb8ba871
        "^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$",    // UUID
    ].map { try! NSRegularExpression(pattern: $0) }

    private static func isVolatile(_ part: String) -> Bool {
        guard part.count >= 3 else { return false }
        let range = NSRange(part.startIndex..., in: part)
        return volatile.contains { $0.firstMatch(in: part, range: range) != nil }
    }
}
