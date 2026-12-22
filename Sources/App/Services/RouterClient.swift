import Foundation

/// Pagine UPnP dei dispositivi e velocità totale letta dal router. Solo lettura e solo indirizzi della rete locale.
final class RouterClient: NSObject, URLSessionTaskDelegate {
    struct Description { var name: String?; var manufacturer: String?; var model: String? }
    struct Totals { let rateIn: Double?; let rateOut: Double?; let bytesIn: UInt64; let bytesOut: UInt64 }
    struct Service: Equatable { let type: String; let control: URL }

    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 4
        c.timeoutIntervalForResource = 8
        c.connectionProxyDictionary = [:]
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    // Nessun reindirizzamento: potrebbe portare fuori dalla rete locale.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }

    private func text(_ request: URLRequest) async -> String? {
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 500_000 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Nome, produttore e modello, più l'eventuale servizio che misura il traffico internet.
    func describe(_ location: String) async -> (Description, Service?)? {
        guard let url = URL(string: location), let xml = await text(URLRequest(url: url)) else { return nil }
        let d = Description(name: Self.tag("friendlyName", xml), manufacturer: Self.tag("manufacturer", xml), model: Self.tag("modelName", xml))
        var service: Service?
        for block in xml.components(separatedBy: "<service>").dropFirst() {
            guard let type = Self.tag("serviceType", block), type.contains(":WANCommonInterfaceConfig:"),
                  let path = Self.tag("controlURL", block),
                  let control = URL(string: path, relativeTo: url)?.absoluteURL, control.host == url.host else { continue }
            service = Service(type: type, control: control)
            break
        }
        return (d, service)
    }

    func totals(_ service: Service) async -> Totals? {
        // I FRITZ!Box danno velocità e contatori insieme; gli altri router solo i contatori, uno alla volta.
        if let xml = await call("GetAddonInfos", service),
           let i = Self.tag("NewByteReceiveRate", xml).flatMap(Double.init), let o = Self.tag("NewByteSendRate", xml).flatMap(Double.init) {
            return Totals(rateIn: i, rateOut: o, bytesIn: 0, bytesOut: 0)
        }
        guard let a = await call("GetTotalBytesReceived", service), let i = Self.tag("NewTotalBytesReceived", a).flatMap(UInt64.init),
              let b = await call("GetTotalBytesSent", service), let o = Self.tag("NewTotalBytesSent", b).flatMap(UInt64.init) else { return nil }
        return Totals(rateIn: nil, rateOut: nil, bytesIn: i, bytesOut: o)
    }

    private func call(_ action: String, _ service: Service, _ arguments: String = "") async -> String? {
        var r = URLRequest(url: service.control)
        r.httpMethod = "POST"
        r.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        r.setValue("\"\(service.type)#\(action)\"", forHTTPHeaderField: "SOAPAction")
        r.httpBody = Data("<?xml version=\"1.0\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body><u:\(action) xmlns:u=\"\(service.type)\">\(arguments)</u:\(action)></s:Body></s:Envelope>".utf8)
        return await text(r)
    }

    // MARK: - Elenco dei dispositivi (FRITZ!Box)

    struct Host { let ip: String; let mac: String?; let name: String; let active: Bool; let wifi: Bool? }

    /// I FRITZ!Box pubblicano sulla rete locale, senza password, l'elenco dei dispositivi che conoscono.
    func hosts(router: String) async -> [Host] {
        let type = "urn:dslforum-org:service:Hosts:1"
        guard let control = URL(string: "http://\(router):49000/upnp/control/hosts") else { return [] }
        let service = Service(type: type, control: control)
        guard let xml = await call("GetHostNumberOfEntries", service),
              let count = Self.tag("NewHostNumberOfEntries", xml).flatMap(Int.init), count > 0 else { return [] }
        return await withTaskGroup(of: Host?.self) { group in
            var next = 0, result: [Host] = []
            func add() {
                guard next < min(count, 512) else { return }
                let i = next
                next += 1
                group.addTask { await self.host(i, service) }
            }
            for _ in 0..<6 { add() }
            for await h in group { if let h { result.append(h) }; add() }
            return result
        }
    }

    private func host(_ index: Int, _ service: Service) async -> Host? {
        guard let xml = await call("GetGenericHostEntry", service, "<NewIndex>\(index)</NewIndex>"),
              let ip = Self.tag("NewIPAddress", xml) else { return nil }
        let wifi: Bool? = Self.tag("NewInterfaceType", xml).map { $0.hasPrefix("802.11") }
        return Host(ip: ip, mac: Self.tag("NewMACAddress", xml)?.lowercased(), name: Self.tag("NewHostName", xml) ?? "",
                    active: Self.tag("NewActive", xml) == "1", wifi: wifi)
    }

    static func tag(_ name: String, _ xml: String) -> String? {
        guard let a = xml.range(of: "<\(name)>"), let b = xml.range(of: "</\(name)>", range: a.upperBound..<xml.endIndex) else { return nil }
        let v = xml[a.upperBound..<b.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
        return v.isEmpty ? nil : String(v.prefix(80))
    }
}
