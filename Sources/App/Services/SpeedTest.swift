import Foundation
import os

/// Risultato di un test di velocità, salvato nello storico.
struct SpeedTestResult: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var downloadMbps: Double
    var uploadMbps: Double
    var pingMs: Double
    var jitterMs: Double
    var operatorName: String?
    var network: String
    var server: String?
    var bytesUsed: Int64
}

/// Test della velocità internet sui server di Cloudflare (speed.cloudflare.com):
/// latenza, download e upload con più connessioni in parallelo.
@MainActor
final class SpeedTester: NSObject, ObservableObject {
    enum Phase: Equatable {
        case idle, latency, download, upload, done, failed(String)

        var label: String {
            switch self {
            case .idle: return "Pronto"
            case .latency: return "Misuro la latenza…"
            case .download: return "Download…"
            case .upload: return "Upload…"
            case .done: return "Completato"
            case .failed(let m): return m
            }
        }

        var running: Bool { self == .latency || self == .download || self == .upload }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var pingMs: Double?
    @Published private(set) var jitterMs: Double?
    @Published private(set) var downloadMbps: Double?
    @Published private(set) var uploadMbps: Double?
    /// Velocità istantanea della fase in corso (Mbps), per il quadrante.
    @Published private(set) var liveMbps: Double = 0
    @Published private(set) var progress: Double = 0
    @Published private(set) var server: String?
    @Published private(set) var bytesUsed: Int64 = 0
    @Published private(set) var history: [SpeedTestResult] = []

    static let base = "https://speed.cloudflare.com"
    static let phaseDuration: TimeInterval = 8
    static let streams = 6
    /// Tetto per fase sulle reti a consumo (hotspot, SIM).
    static let meteredCapPerPhase: Int64 = 40_000_000

    private let log = Logger(subsystem: "DataLeash", category: "speedtest")
    private let counter = TransferCounter()
    private var session: URLSession?
    private var task: Task<Void, Never>?
    private var capPerPhase: Int64?
    private var historyURL: URL {
        AppModel.supportDirectory.appendingPathComponent("speedtests.json")
    }

    override init() {
        super.init()
        if let data = try? Data(contentsOf: historyURL),
           let list = try? JSONDecoder().decode([SpeedTestResult].self, from: data) {
            history = list
        }
    }

    func start(operatorName: String?, network: String, metered: Bool) {
        guard !phase.running else { return }
        capPerPhase = metered ? Self.meteredCapPerPhase : nil
        pingMs = nil; jitterMs = nil; downloadMbps = nil; uploadMbps = nil
        liveMbps = 0; progress = 0; server = nil; bytesUsed = 0
        task = Task { await run(operatorName: operatorName, network: network) }
    }

    func cancel() {
        task?.cancel()
        session?.invalidateAndCancel()
        session = nil
        phase = .idle
        liveMbps = 0
    }

    func deleteHistory() {
        history = []
        saveHistory()
    }

    // MARK: - Esecuzione

    private func run(operatorName: String?, network: String) async {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        config.httpMaximumConnectionsPerHost = Self.streams + 2
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config, delegate: counter, delegateQueue: nil)
        self.session = session
        defer { session.invalidateAndCancel(); self.session = nil }

        do {
            phase = .latency
            let (ping, jitter) = try await measureLatency(session)
            pingMs = ping
            jitterMs = jitter
            try Task.checkCancellation()

            phase = .download
            downloadMbps = try await measureTransfer(session, upload: false)
            try Task.checkCancellation()

            phase = .upload
            uploadMbps = try await measureTransfer(session, upload: true)

            liveMbps = 0
            progress = 1
            phase = .done
            let result = SpeedTestResult(date: Date(), downloadMbps: downloadMbps ?? 0, uploadMbps: uploadMbps ?? 0,
                                         pingMs: ping, jitterMs: jitter, operatorName: operatorName,
                                         network: network, server: server, bytesUsed: bytesUsed)
            history.insert(result, at: 0)
            if history.count > 50 { history.removeLast(history.count - 50) }
            saveHistory()
            log.notice("Test: ↓\(result.downloadMbps, privacy: .public) ↑\(result.uploadMbps, privacy: .public) Mbps, ping \(ping, privacy: .public) ms")
        } catch is CancellationError {
            phase = .idle
        } catch {
            if Task.isCancelled { phase = .idle; return }
            liveMbps = 0
            for t in await session.allTasks { t.cancel() }
            phase = .failed("Test non riuscito: \(error.localizedDescription)")
        }
    }

    /// Latenza: richieste vuote in sequenza sulla stessa connessione, senza il tempo di elaborazione del server.
    private func measureLatency(_ session: URLSession) async throws -> (Double, Double) {
        var samples: [Double] = []
        for i in 0..<11 {
            try Task.checkCancellation()
            var req = URLRequest(url: URL(string: "\(Self.base)/__down?bytes=0")!)
            req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let t0 = Date()
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                throw http.statusCode == 429 ? SpeedTestError.rateLimited : SpeedTestError.http(http.statusCode)
            }
            var ms = Date().timeIntervalSince(t0) * 1000
            bytesUsed += Int64(data.count) + 600
            if let http = resp as? HTTPURLResponse {
                if server == nil { server = Self.serverName(http) }
                // Il server riporta il tempo di andata e ritorno misurato sulla connessione TCP (µs).
                if let timing = http.value(forHTTPHeaderField: "Server-Timing"),
                   let rtt = Self.tcpRTT(timing) {
                    ms = rtt
                }
            }
            if i > 0 { samples.append(ms) } // la prima apre la connessione
            progress = Double(i + 1) / 11
        }
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        let jitter = zip(samples, samples.dropFirst()).map { abs($0 - $1) }.reduce(0, +) / Double(max(samples.count - 1, 1))
        return (median, jitter)
    }

    /// Download o upload con più connessioni per `phaseDuration` secondi.
    /// Il primo secondo e mezzo (avvio delle connessioni) non entra nella media.
    private func measureTransfer(_ session: URLSession, upload: Bool) async throws -> Double {
        counter.reset()
        let start = Date()
        let warmup: TimeInterval = 1.0

        var payload = Data(count: upload ? 4 * 1024 * 1024 : 0)
        payload.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        func launch() {
            if upload {
                var req = URLRequest(url: URL(string: "\(Self.base)/__up")!)
                req.httpMethod = "POST"
                req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                session.uploadTask(with: req, from: payload).resume()
            } else {
                let req = URLRequest(url: URL(string: "\(Self.base)/__down?bytes=25000000")!)
                session.dataTask(with: req).resume()
            }
        }
        counter.onTaskFinished = { [weak counter] in
            // Mantiene sempre `streams` connessioni attive fino alla fine della fase.
            guard let counter, !counter.stopped else { return }
            launch()
        }
        for _ in 0..<Self.streams { launch() }

        // Campioni (istante, byte totali) ogni decimo di secondo.
        var samples: [(Date, Int64)] = []
        var firstByteAt: Date?
        while true {
            try await Task.sleep(nanoseconds: 100_000_000)
            try Task.checkCancellation()
            let now = Date()
            let elapsed = now.timeIntervalSince(start)
            let bytes = counter.bytes
            samples.append((now, bytes))
            if firstByteAt == nil && bytes > 0 { firstByteAt = now }
            if let first = samples.last(where: { now.timeIntervalSince($0.0) >= 1.0 }) ?? samples.first, now > first.0 {
                liveMbps = Double(bytes - first.1) * 8 / now.timeIntervalSince(first.0) / 1_000_000
            }
            progress = min(elapsed / Self.phaseDuration, 1)
            if counter.errorCount > 20 || (counter.httpStatus != 0 && elapsed > 2 && bytes < 1_000_000) {
                switch counter.httpStatus {
                case 429: throw SpeedTestError.rateLimited
                case 0: throw URLError(.cannotConnectToHost)
                default: throw SpeedTestError.http(counter.httpStatus)
                }
            }
            if elapsed >= Self.phaseDuration { break }
            if let cap = capPerPhase, bytes >= cap { break }
        }
        counter.stopped = true
        for t in await session.allTasks { t.cancel() }
        try await Task.sleep(nanoseconds: 400_000_000) // lascia chiudere le connessioni prima della fase successiva
        counter.onTaskFinished = nil
        bytesUsed += counter.bytes

        guard let firstByteAt, let end = samples.last, end.1 > 0 else { throw URLError(.networkConnectionLost) }
        // Misura dopo il riscaldamento delle connessioni; se la fase è stata breve (tetto dati)
        // parte dal primo byte ricevuto.
        let warmEnd = firstByteAt.addingTimeInterval(warmup)
        let from = (end.0.timeIntervalSince(warmEnd) >= 2
                    ? samples.first(where: { $0.0 >= warmEnd })
                    : samples.first(where: { $0.0 >= firstByteAt })) ?? samples[0]
        let seconds = end.0.timeIntervalSince(from.0)
        guard seconds > 0.15 else { return Double(end.1) * 8 / end.0.timeIntervalSince(start) / 1_000_000 }
        return Double(end.1 - from.1) * 8 / seconds / 1_000_000
    }

    // MARK: - Utilità

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: historyURL, options: .atomic)
        }
    }

    private static func serverName(_ http: HTTPURLResponse) -> String? {
        let colo = http.value(forHTTPHeaderField: "colo") ?? http.value(forHTTPHeaderField: "cf-meta-colo")
        guard let colo else { return "Cloudflare" }
        let cities = ["MXP": "Milano", "FCO": "Roma", "PMO": "Palermo", "ZRH": "Zurigo", "FRA": "Francoforte",
                      "MRS": "Marsiglia", "VIE": "Vienna", "MUC": "Monaco", "CDG": "Parigi", "AMS": "Amsterdam", "LHR": "Londra"]
        return "Cloudflare \(cities[colo].map { "\($0) (\(colo))" } ?? colo)"
    }

    /// Estrae `rtt=` (microsecondi) da `Server-Timing: cfL4;desc="?proto=TCP&rtt=11141&…"` e lo restituisce in ms.
    private static func tcpRTT(_ header: String) -> Double? {
        guard let range = header.range(of: "&rtt=") ?? header.range(of: "?rtt=") else { return nil }
        let digits = header[range.upperBound...].prefix { $0.isNumber }
        return Double(digits).map { $0 / 1000 }
    }
}

enum SpeedTestError: LocalizedError {
    case rateLimited
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .rateLimited: return "il server dei test ha ricevuto troppe richieste da questa connessione. Riprova tra qualche minuto."
        case .http(let code): return "il server dei test ha risposto con l'errore \(code)."
        }
    }
}

/// Conta i byte trasferiti dalle connessioni del test (callback su una coda di sistema).
final class TransferCounter: NSObject, URLSessionDataDelegate {
    private let lock = NSLock()
    private var _bytes: Int64 = 0
    private var _errors = 0
    private var _stopped = false
    private var _httpStatus = 0
    var onTaskFinished: (() -> Void)?

    var bytes: Int64 { lock.withLock { _bytes } }
    var errorCount: Int { lock.withLock { _errors } }
    /// Ultimo codice HTTP diverso da 200 ricevuto (es. 429 se il server limita i test).
    var httpStatus: Int { lock.withLock { _httpStatus } }
    var stopped: Bool {
        get { lock.withLock { _stopped } }
        set { lock.withLock { _stopped = newValue } }
    }

    func reset() {
        lock.withLock { _bytes = 0; _errors = 0; _stopped = false; _httpStatus = 0 }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            lock.withLock { _httpStatus = http.statusCode; _errors += 1 }
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.withLock { _bytes += Int64(data.count) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        lock.withLock { _bytes += bytesSent }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error as? URLError, error.code != .cancelled {
            lock.withLock { _errors += 1 }
        }
        onTaskFinished?()
    }
}
