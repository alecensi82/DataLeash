import Foundation
import NetworkExtension
import os

final class FilterDataProvider: NEFilterDataProvider {
    private let engine = FilterEngine.shared
    private let resolver = AppIdentityResolver()
    private let log = Logger(subsystem: DLConstants.logSubsystem, category: "provider")

    /// Dimensione del peek in modalità ispezione completa.
    static let peekSize = 256 * 1024

    override func startFilter(completionHandler: @escaping (Error?) -> Void) {
        log.notice("startFilter")
        let settings = NEFilterSettings(rules: Self.localNetworkRules(), defaultAction: .filterData)
        apply(settings) { [weak self] error in
            if let error {
                self?.log.error("apply(settings) fallito: \(error.localizedDescription, privacy: .public)")
            }
            self?.engine.setFiltering(error == nil)
            completionHandler(error)
        }
    }

    override func stopFilter(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        log.notice("stopFilter reason=\(reason.rawValue, privacy: .public)")
        engine.setFiltering(false)
        engine.flush()
        completionHandler()
    }

    /// Le reti locali non consumano il piano dati: escluse dal filtro.
    static func localNetworkRules() -> [NEFilterRule] {
        let networks: [(String, Int)] = [
            ("10.0.0.0", 8), ("172.16.0.0", 12), ("192.168.0.0", 16),
            ("100.64.0.0", 10), // CGNAT/Tailscale: il traffico vero passa dal tunnel ed è già contato
            ("127.0.0.0", 8), ("169.254.0.0", 16), ("224.0.0.0", 4),
            ("::1", 128), ("fe80::", 10), ("fc00::", 7), ("ff00::", 8),
        ]
        return networks.map { address, prefix in
            let endpoint = NWHostEndpoint(hostname: address, port: "0")
            let rule = NENetworkRule(destinationNetwork: endpoint, prefix: prefix, protocol: .any)
            return NEFilterRule(networkRule: rule, action: .allow)
        }
    }

    // MARK: - Nuovi flussi

    override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
        guard let socketFlow = flow as? NEFilterSocketFlow else { return .allow() }
        // Dispositivi della stessa rete (es. NAS con IPv6 pubblico): non è traffico internet.
        if let remote = socketFlow.remoteEndpoint as? NWHostEndpoint,
           LocalNetwork.shared.isOnLink(remote.hostname) {
            return .allow()
        }
        let app = resolver.resolve(flow)

        guard engine.permits(app) else {
            engine.recordBlocked(app)
            log.notice("BLOCCATO \(app.name, privacy: .public) [\(app.key, privacy: .public)]")
            return .drop()
        }

        if engine.deepInspection {
            engine.registerFlow(flow.identifier, app: app, deep: true)
            return .filterDataVerdict(withFilterInbound: true, peekInboundBytes: Self.peekSize,
                                      filterOutbound: true, peekOutboundBytes: Self.peekSize)
        }

        engine.registerFlow(flow.identifier, app: app, deep: false)
        let verdict = NEFilterNewFlowVerdict.allow()
        verdict.shouldReport = true
        verdict.statisticsReportFrequency = .medium
        return verdict
    }

    // MARK: - Ispezione completa

    override func handleInboundData(from flow: NEFilterFlow, readBytesStartOffset offset: Int, readBytes: Data) -> NEFilterDataVerdict {
        dataVerdict(flow: flow, inBytes: readBytes.count, outBytes: 0)
    }

    override func handleOutboundData(from flow: NEFilterFlow, readBytesStartOffset offset: Int, readBytes: Data) -> NEFilterDataVerdict {
        dataVerdict(flow: flow, inBytes: 0, outBytes: readBytes.count)
    }

    private func dataVerdict(flow: NEFilterFlow, inBytes: Int, outBytes: Int) -> NEFilterDataVerdict {
        guard let app = engine.app(forFlow: flow.identifier) else { return .allow() }
        // Le regole possono essere cambiate: blocca anche le connessioni già aperte.
        guard engine.permits(app) else {
            engine.recordBlocked(app)
            engine.removeFlow(flow.identifier)
            log.notice("CHIUSO (connessione aperta) \(app.name, privacy: .public)")
            return .drop()
        }
        engine.addBytes(flow: flow.identifier, inBytes: Int64(inBytes), outBytes: Int64(outBytes))
        return NEFilterDataVerdict(passBytes: max(inBytes, outBytes), peekBytes: Self.peekSize)
    }

    override func handleInboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        .allow()
    }

    override func handleOutboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        engine.removeFlow(flow.identifier)
        return .allow()
    }

    // MARK: - Report di sistema

    override func handle(_ report: NEFilterReport) {
        guard let flow = report.flow else { return }
        switch report.event {
        case .statistics, .flowClosed, .dataDecision:
            engine.updateCumulative(flow: flow.identifier,
                                    totalIn: Int64(report.bytesInboundCount),
                                    totalOut: Int64(report.bytesOutboundCount),
                                    closed: report.event == .flowClosed)
        default:
            break
        }
    }
}
