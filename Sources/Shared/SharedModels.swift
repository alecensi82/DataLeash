import Foundation

/// Costanti condivise tra app ed estensione.
enum DLConstants {
    static let logSubsystem = "DataLeashFilter"
    static let dnsResponderPath = "/usr/sbin/mDNSResponder"
    static let unknownAppKey = "unknown"
}

/// Contatore di byte diviso tra scaricati/inviati e DataLeash accesa/spenta.
struct ByteCounter: Codable, Equatable, Hashable {
    var inOn: Int64 = 0
    var outOn: Int64 = 0
    var inOff: Int64 = 0
    var outOff: Int64 = 0

    var bytesIn: Int64 { inOn + inOff }
    var bytesOut: Int64 { outOn + outOff }
    var on: Int64 { inOn + outOn }
    var off: Int64 { inOff + outOff }
    var total: Int64 { bytesIn + bytesOut }
    var isZero: Bool { total == 0 }

    mutating func add(inBytes: Int64, outBytes: Int64, active: Bool) {
        if active {
            inOn += inBytes
            outOn += outBytes
        } else {
            inOff += inBytes
            outOff += outBytes
        }
    }

    mutating func add(_ other: ByteCounter) {
        inOn += other.inOn
        outOn += other.outOn
        inOff += other.inOff
        outOff += other.outOff
    }

    /// Solo la parte contata con DataLeash accesa.
    var onlyOn: ByteCounter { ByteCounter(inOn: inOn, outOn: outOn, inOff: 0, outOff: 0) }
    /// Solo la parte contata con DataLeash spenta.
    var onlyOff: ByteCounter { ByteCounter(inOn: 0, outOn: 0, inOff: inOff, outOff: outOff) }

    static func + (lhs: ByteCounter, rhs: ByteCounter) -> ByteCounter {
        var result = lhs
        result.add(rhs)
        return result
    }
}

/// Regole effettive applicate dall'estensione.
/// Le app sono identificate da una chiave: il percorso del bundle .app più esterno,
/// oppure il percorso dell'eseguibile per i processi senza bundle.
struct FilterState: Codable, Equatable {
    /// DataLeash accesa: tutto ciò che non è consentito viene bloccato.
    var active = false
    /// App consentite (profilo corrente).
    var allowed: Set<String> = []
    /// Consensi temporanei: chiave -> scadenza.
    var tempAllowed: [String: Date] = [:]
    /// Limite raggiunto con blocco: blocca tutto, anche le app consentite.
    var blockAll = false
    /// Conteggio byte per byte (filterDataVerdict) invece dei report di sistema.
    var deepInspection = false

    func permits(_ key: String, now: Date = Date()) -> Bool {
        if blockAll { return false }
        if !active { return true }
        if allowed.contains(key) { return true }
        if let expiry = tempAllowed[key], expiry > now { return true }
        return false
    }
}

/// Consumi e blocchi di una singola app dall'ultimo drain.
struct AppReport: Codable, Equatable {
    var key: String
    var name: String
    /// Percorso reale più recente (la chiave può contenere "*").
    var path: String?
    var counter = ByteCounter()
    var blockedFlows = 0
    var lastBlocked: Date?
}

/// Report che l'app preleva periodicamente dall'estensione.
struct FilterReport: Codable {
    var apps: [String: AppReport] = [:]
    var openFlows = 0
    var deepInspection = false
    /// macOS ha avviato il filtraggio? L'estensione può rispondere anche quando non filtra nulla.
    /// nil = estensioni fino alla 1.5, che non lo dicono.
    var filtering: Bool?

    var isEmpty: Bool { apps.isEmpty }

    mutating func addBytes(key: String, name: String, path: String?, inBytes: Int64, outBytes: Int64, active: Bool) {
        var entry = apps[key] ?? AppReport(key: key, name: name, path: path)
        entry.counter.add(inBytes: inBytes, outBytes: outBytes, active: active)
        apps[key] = entry
    }

    mutating func addBlocked(key: String, name: String, path: String?, at date: Date) {
        var entry = apps[key] ?? AppReport(key: key, name: name, path: path)
        entry.blockedFlows += 1
        entry.lastBlocked = date
        apps[key] = entry
    }
}

/// Protocollo XPC esposto dall'estensione sul suo NEMachServiceName.
@objc(DLFilterXPCProtocol)
protocol FilterXPCProtocol {
    /// Riceve un FilterState codificato in JSON.
    func setState(_ data: Data, reply: @escaping (Bool) -> Void)
    /// Restituisce (e azzera) i consumi in sospeso come FilterReport JSON.
    func drainReport(reply: @escaping (Data) -> Void)
    /// Versione dell'estensione.
    func version(reply: @escaping (String) -> Void)
}

enum Coder {
    static func encode<T: Encodable>(_ value: T) -> Data {
        (try? JSONEncoder().encode(value)) ?? Data()
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        try? JSONDecoder().decode(type, from: data)
    }
}

extension NSLock {
    @discardableResult
    func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
