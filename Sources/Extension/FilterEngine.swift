import Foundation
import os

/// Stato di un flusso consentito, per calcolare le differenze dei report.
struct FlowInfo {
    let app: AppIdentity
    let deep: Bool
    var lastIn: Int64 = 0
    var lastOut: Int64 = 0
    var touched = Date()
}

/// Cuore del filtro: regole, flussi aperti e consumi in sospeso.
/// Thread-safe; salva regole e consumi nel contenitore dell'estensione,
/// così il blocco continua anche quando l'app non è in esecuzione.
final class FilterEngine {
    static let shared = FilterEngine()

    private let log = Logger(subsystem: DLConstants.logSubsystem, category: "engine")
    private let lock = NSLock()
    private var state = FilterState()
    private var pending = FilterReport()
    private var flows: [UUID: FlowInfo] = [:]
    private var dirty = false
    private var filtering = false
    private let stateURL: URL
    private let pendingURL: URL
    private let ioQueue = DispatchQueue(label: "DataLeashFilter.engine.io")
    private var timer: DispatchSourceTimer?

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("DataLeashFilter", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        stateURL = dir.appendingPathComponent("state.json")
        pendingURL = dir.appendingPathComponent("pending.json")

        if let data = try? Data(contentsOf: stateURL), let saved = Coder.decode(FilterState.self, from: data) {
            state = saved
        }
        if let data = try? Data(contentsOf: pendingURL), let saved = Coder.decode(FilterReport.self, from: data) {
            pending = saved
        }
        log.notice("Engine pronto: active=\(self.state.active, privacy: .public) allowed=\(self.state.allowed.count, privacy: .public) deep=\(self.state.deepInspection, privacy: .public)")

        let t = DispatchSource.makeTimerSource(queue: ioQueue)
        t.schedule(deadline: .now() + 15, repeating: 15)
        t.setEventHandler { [weak self] in self?.periodic() }
        t.resume()
        timer = t
    }

    // MARK: - Regole

    var deepInspection: Bool { lock.locked { state.deepInspection } }
    var isActive: Bool { lock.locked { state.active } }

    func currentState() -> FilterState { lock.locked { state } }

    func setState(_ newState: FilterState) {
        let changed: Bool = lock.locked {
            let c = state != newState
            state = newState
            return c
        }
        guard changed else { return }
        log.notice("Nuove regole: active=\(newState.active, privacy: .public) allowed=\(newState.allowed.count, privacy: .public) temp=\(newState.tempAllowed.count, privacy: .public) blockAll=\(newState.blockAll, privacy: .public) deep=\(newState.deepInspection, privacy: .public)")
        let data = Coder.encode(newState)
        let url = stateURL
        ioQueue.async { try? data.write(to: url, options: .atomic) }
    }

    /// DNS e DataLeash stessa sono sempre consentiti; anche i flussi senza app (kernel).
    func isAlwaysAllowed(_ app: AppIdentity) -> Bool {
        app.key == DLConstants.dnsResponderPath
            || app.key == DLConstants.unknownAppKey
            || app.key.hasSuffix("/DataLeash.app")
            || app.key.hasPrefix("id:") && app.key.contains(".DataLeash")
    }

    func permits(_ app: AppIdentity) -> Bool {
        if isAlwaysAllowed(app) { return true }
        return lock.locked { state.permits(app.key) }
    }

    // MARK: - Flussi

    func registerFlow(_ id: UUID, app: AppIdentity, deep: Bool) {
        lock.locked { flows[id] = FlowInfo(app: app, deep: deep) }
    }

    func app(forFlow id: UUID) -> AppIdentity? {
        lock.locked { flows[id]?.app }
    }

    func removeFlow(_ id: UUID) {
        lock.locked { _ = flows.removeValue(forKey: id) }
    }

    func recordBlocked(_ app: AppIdentity) {
        lock.locked {
            pending.addBlocked(key: app.key, name: app.name, path: app.path, at: Date())
            dirty = true
        }
    }

    /// Ispezione completa: byte effettivamente passati.
    func addBytes(flow id: UUID, inBytes: Int64, outBytes: Int64) {
        lock.locked {
            guard var info = flows[id] else { return }
            pending.addBytes(key: info.app.key, name: info.app.name, path: info.app.path, inBytes: inBytes, outBytes: outBytes, active: state.active)
            info.touched = Date()
            flows[id] = info
            dirty = true
        }
    }

    /// Report di sistema: i contatori sono cumulativi per flusso, si conta la differenza.
    func updateCumulative(flow id: UUID, totalIn: Int64, totalOut: Int64, closed: Bool) {
        lock.locked {
            guard var info = flows[id], !info.deep else { return }
            let deltaIn = totalIn >= info.lastIn ? totalIn - info.lastIn : totalIn
            let deltaOut = totalOut >= info.lastOut ? totalOut - info.lastOut : totalOut
            info.lastIn = totalIn
            info.lastOut = totalOut
            info.touched = Date()
            if deltaIn > 0 || deltaOut > 0 {
                pending.addBytes(key: info.app.key, name: info.app.name, path: info.app.path, inBytes: deltaIn, outBytes: deltaOut, active: state.active)
                dirty = true
            }
            if closed {
                flows.removeValue(forKey: id)
            } else {
                flows[id] = info
            }
        }
    }

    // MARK: - Report

    func setFiltering(_ on: Bool) { lock.locked { filtering = on } }

    func drain() -> FilterReport {
        lock.locked {
            var report = pending
            report.openFlows = flows.count
            report.deepInspection = state.deepInspection
            report.filtering = filtering
            pending = FilterReport()
            dirty = true
            return report
        }
    }

    func flush() {
        let data: Data = lock.locked {
            dirty = false
            return Coder.encode(pending)
        }
        try? data.write(to: pendingURL, options: .atomic)
    }

    private func periodic() {
        let cutoff = Date().addingTimeInterval(-3 * 3600)
        let needsSave: Bool = lock.locked {
            flows = flows.filter { $0.value.touched > cutoff }
            return dirty
        }
        if needsSave { flush() }
    }
}
