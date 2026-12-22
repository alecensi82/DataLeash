import Foundation
import NetworkExtension
import Security
import Darwin
import os

/// Identità di un'app come la vede il filtro.
struct AppIdentity: Hashable {
    let key: String
    let name: String
    var path: String?

    static let unknown = AppIdentity(key: DLConstants.unknownAppKey, name: "Sconosciuto")
}

/// Ricava l'app responsabile di un flusso: prima dall'audit token
/// (SecCodeCopyGuestWithAttributes), poi dal percorso del bundle .app più esterno,
/// così gli helper (es. "Google Chrome Helper.app") vengono raggruppati con l'app principale.
final class AppIdentityResolver {
    private var cache: [Data: AppIdentity] = [:]
    private let lock = NSLock()

    func resolve(_ flow: NEFilterFlow) -> AppIdentity {
        // sourceAppAuditToken: l'app "responsabile" (tiene conto della delega dei socket,
        // es. WebKit.Networking -> Safari). sourceProcessAuditToken: il processo reale.
        var tokens: [Data] = []
        if let token = flow.sourceAppAuditToken, !token.isEmpty { tokens.append(token) }
        if let token = flow.sourceProcessAuditToken, !token.isEmpty { tokens.append(token) }
        for token in tokens {
            if let identity = identity(forToken: token) { return identity }
        }
        diagnose(flow, tokens: tokens)
        return .unknown
    }

    // MARK: - Diagnostica: registra (una volta per PID) i flussi che restano senza app

    private let log = Logger(subsystem: DLConstants.logSubsystem, category: "identity")
    private var diagnosedPIDs = Set<Int32>()

    static func pid(fromAuditToken token: Data) -> Int32? {
        // audit_token_t = 8 x UInt32; il PID è val[5].
        guard token.count >= 32 else { return nil }
        return token.withUnsafeBytes { $0.load(fromByteOffset: 20, as: Int32.self) }
    }

    static func procPath(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let n = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return n > 0 ? String(cString: buffer) : nil
    }

    private func diagnose(_ flow: NEFilterFlow, tokens: [Data]) {
        let pids = tokens.compactMap(Self.pid(fromAuditToken:))
        let key = pids.first ?? -1
        let isNew = lock.locked { diagnosedPIDs.insert(key).inserted }
        guard isNew else { return }
        var statuses: [String] = []
        for token in tokens {
            var code: SecCode?
            let attributes = [kSecGuestAttributeAudit: token] as CFDictionary
            let st = SecCodeCopyGuestWithAttributes(nil, attributes, SecCSFlags(), &code)
            statuses.append("\(st)")
        }
        let paths = pids.map { "\($0)=\(Self.procPath(pid: $0) ?? "nil")" }
        var remote = "?"
        var proto = "?"
        if let sf = flow as? NEFilterSocketFlow {
            remote = sf.remoteEndpoint.map { "\($0)" } ?? "nil"
            proto = "\(sf.socketProtocol)"
        }
        log.notice("UNKNOWN appTok=\(flow.sourceAppAuditToken != nil, privacy: .public) procTok=\(flow.sourceProcessAuditToken != nil, privacy: .public) secStatus=\(statuses.joined(separator: ","), privacy: .public) pids=\(paths.joined(separator: " "), privacy: .public) remote=\(remote, privacy: .public) proto=\(proto, privacy: .public) dir=\(flow.direction.rawValue, privacy: .public)")
    }

    private func identity(forToken token: Data) -> AppIdentity? {
        if let cached = lock.locked({ cache[token] }) {
            return cached
        }
        // 1) Firma del codice (preciso, ma la sandbox può negarlo con EPERM per alcuni eseguibili).
        // 2) Ripiego: percorso del processo dal PID contenuto nel token.
        guard let path = Self.codePath(forAuditToken: token)
                ?? Self.pid(fromAuditToken: token).flatMap(Self.procPath(pid:)) else { return nil }
        let identity = Self.identity(forPath: path)
        lock.locked {
            if cache.count > 4000 { cache.removeAll(keepingCapacity: true) }
            cache[token] = identity
        }
        return identity
    }

    static func codePath(forAuditToken token: Data) -> String? {
        var code: SecCode?
        let attributes = [kSecGuestAttributeAudit: token] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, SecCSFlags(), &code) == errSecSuccess,
              let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, SecCSFlags(), &staticCode) == errSecSuccess,
              let staticCode else { return nil }
        var url: CFURL?
        guard SecCodeCopyPath(staticCode, SecCSFlags(), &url) == errSecSuccess,
              let url else { return nil }
        return (url as URL).path
    }

    static func identity(forPath path: String) -> AppIdentity {
        let components = (path as NSString).pathComponents
        if let index = components.firstIndex(where: { $0.hasSuffix(".app") }) {
            let appPath = NSString.path(withComponents: Array(components[0...index]))
            let name = (components[index] as NSString).deletingPathExtension
            return AppIdentity(key: AppKey.canonical(appPath), name: name, path: appPath)
        }
        return AppIdentity(key: AppKey.canonical(path), name: AppKey.fallbackName(path), path: path)
    }

    static func friendlyName(fromSigningID id: String) -> String {
        // "ABCDE12345.com.example.App" -> "App"
        id.split(separator: ".").last.map(String.init) ?? id
    }
}
