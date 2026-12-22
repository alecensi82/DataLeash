import Foundation
import os

/// Client XPC verso l'estensione (NEMachServiceName).
final class FilterClient {
    private let log = Logger(subsystem: "DataLeash", category: "xpc")
    private var connection: NSXPCConnection?
    private let machServiceName: String
    private let teamID: String

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        machServiceName = info["DLMachServiceName"] as? String ?? ""
        teamID = info["DLTeamID"] as? String ?? ""
    }

    private func makeConnection() -> NSXPCConnection {
        let c = NSXPCConnection(machServiceName: machServiceName, options: [])
        c.remoteObjectInterface = NSXPCInterface(with: FilterXPCProtocol.self)
        if !teamID.isEmpty {
            c.setCodeSigningRequirement("anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\"")
        }
        c.invalidationHandler = { [weak self] in
            DispatchQueue.main.async { self?.connection = nil }
        }
        c.interruptionHandler = { [weak self] in
            DispatchQueue.main.async {
                self?.connection?.invalidate()
                self?.connection = nil
            }
        }
        c.resume()
        return c
    }

    private func proxy(onError: @escaping (Error) -> Void) -> FilterXPCProtocol? {
        guard !machServiceName.isEmpty else { return nil }
        if connection == nil { connection = makeConnection() }
        return connection?.remoteObjectProxyWithErrorHandler { error in
            DispatchQueue.main.async { onError(error) }
        } as? FilterXPCProtocol
    }

    func setState(_ state: FilterState, completion: @escaping (Bool) -> Void) {
        let once = Once(completion)
        guard let p = proxy(onError: { _ in once.call(false) }) else { return once.call(false) }
        p.setState(Coder.encode(state)) { ok in DispatchQueue.main.async { once.call(ok) } }
    }

    func drainReport(completion: @escaping (FilterReport?) -> Void) {
        let once = Once(completion)
        guard let p = proxy(onError: { _ in once.call(nil) }) else { return once.call(nil) }
        p.drainReport { data in
            let report = Coder.decode(FilterReport.self, from: data)
            DispatchQueue.main.async { once.call(report) }
        }
    }

    func version(completion: @escaping (String?) -> Void) {
        let once = Once(completion)
        guard let p = proxy(onError: { _ in once.call(nil) }) else { return once.call(nil) }
        p.version { v in DispatchQueue.main.async { once.call(v) } }
    }

    func reset() {
        connection?.invalidate()
        connection = nil
    }
}

/// Garantisce che un completion venga chiamato una sola volta (risposta o errore).
private final class Once<T> {
    private var fn: ((T) -> Void)?
    private let lock = NSLock()
    init(_ fn: @escaping (T) -> Void) { self.fn = fn }
    func call(_ value: T) {
        let f: ((T) -> Void)? = lock.locked {
            let f = fn
            fn = nil
            return f
        }
        f?(value)
    }
}
