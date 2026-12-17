import Foundation
import Network

/// Operatore della connessione attuale, ricavato dall'ASN dell'IP pubblico.
struct OperatorInfo: Equatable {
    let asn: String      // es. "AS202613"
    let org: String      // es. "Aruba S.p.A."
}

/// Interroga un servizio che restituisce ASN e intestatario dell'IP pubblico del chiamante.
/// La richiesta viene vincolata all'interfaccia fisica, così una VPN non falsa il risultato.
enum OperatorLookup {
    static func lookup(interface: NWInterface?, completion: @escaping (OperatorInfo?) -> Void) {
        fetch(host: "ifconfig.co", path: "/json", interface: interface) { data in
            if let data, let info = parseIfconfig(data) { return completion(info) }
            fetch(host: "ipinfo.io", path: "/json", interface: interface) { data in
                completion(data.flatMap(parseIpinfo))
            }
        }
    }

    // MARK: - Parsing

    static func parseIfconfig(_ data: Data) -> OperatorInfo? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let asn = json["asn"] as? String, !asn.isEmpty else { return nil }
        let org = (json["asn_org"] as? String) ?? asn
        return OperatorInfo(asn: asn.uppercased(), org: org)
    }

    static func parseIpinfo(_ data: Data) -> OperatorInfo? {
        // "org": "AS202613 Aruba S.p.A."
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let org = json["org"] as? String else { return nil }
        let parts = org.split(separator: " ", maxSplits: 1).map(String.init)
        guard let first = parts.first, first.uppercased().hasPrefix("AS") else { return nil }
        return OperatorInfo(asn: first.uppercased(), org: parts.count > 1 ? parts[1] : first)
    }

    // MARK: - HTTPS minimale su NWConnection

    private static func fetch(host: String, path: String, interface: NWInterface?,
                              completion: @escaping (Data?) -> Void) {
        let params = NWParameters(tls: NWProtocolTLS.Options(), tcp: NWProtocolTCP.Options())
        if let interface { params.requiredInterface = interface }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: 443, using: params)
        let queue = DispatchQueue(label: "DataLeash.operator.\(host)")
        var buffer = Data()
        var finished = false

        func finish(_ data: Data?) {
            guard !finished else { return }
            finished = true
            connection.cancel()
            DispatchQueue.main.async { completion(data) }
        }

        func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                if let data { buffer.append(data) }
                if isComplete || error != nil || buffer.count > 512_000 {
                    finish(body(of: buffer))
                } else {
                    receive()
                }
            }
        }

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let request = "GET \(path) HTTP/1.0\r\nHost: \(host)\r\nUser-Agent: DataLeash/1.0\r\nAccept: application/json\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(request.utf8), completion: .contentProcessed { _ in })
                receive()
            case .failed, .waiting:
                finish(nil)
            default:
                break
            }
        }
        queue.asyncAfter(deadline: .now() + 10) { finish(nil) }
        connection.start(queue: queue)
    }

    private static func body(of response: Data) -> Data? {
        guard let separator = response.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: response[response.startIndex..<separator.lowerBound], as: UTF8.self)
        let status = head.split(separator: " ").dropFirst().first
        guard head.hasPrefix("HTTP/1."), status == "200" else { return nil }
        return Data(response[separator.upperBound...])
    }
}
