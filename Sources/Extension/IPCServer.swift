import Foundation
import os

/// NSXPCListener sul NEMachServiceName dichiarato nell'Info.plist dell'estensione.
/// Il nome finisce con il numero di build: durante un aggiornamento macOS può avviare la nuova estensione
/// un istante prima che la vecchia sia chiusa e, con lo stesso nome, la nuova resterebbe irraggiungibile.
/// Accetta solo client firmati dallo stesso team (chiave Info.plist DLTeamID).
final class IPCServer: NSObject, NSXPCListenerDelegate, FilterXPCProtocol {
    static let shared = IPCServer()

    private let log = Logger(subsystem: DLConstants.logSubsystem, category: "ipc")
    private var listener: NSXPCListener?

    func start() {
        guard let neInfo = Bundle.main.object(forInfoDictionaryKey: "NetworkExtension") as? [String: Any],
              let machName = neInfo["NEMachServiceName"] as? String else {
            log.fault("NEMachServiceName mancante nell'Info.plist")
            return
        }
        let listener = NSXPCListener(machServiceName: machName)
        listener.delegate = self
        listener.resume()
        self.listener = listener
        log.notice("XPC in ascolto su \(machName, privacy: .public)")
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        if let team = Bundle.main.object(forInfoDictionaryKey: "DLTeamID") as? String, !team.isEmpty {
            connection.setCodeSigningRequirement("anchor apple generic and certificate leaf[subject.OU] = \"\(team)\"")
        }
        connection.exportedInterface = NSXPCInterface(with: FilterXPCProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    // MARK: - FilterXPCProtocol

    func setState(_ data: Data, reply: @escaping (Bool) -> Void) {
        guard let state = Coder.decode(FilterState.self, from: data) else {
            log.error("setState: dati non validi")
            reply(false)
            return
        }
        FilterEngine.shared.setState(state)
        reply(true)
    }

    func drainReport(reply: @escaping (Data) -> Void) {
        reply(Coder.encode(FilterEngine.shared.drain()))
    }

    func version(reply: @escaping (String) -> Void) {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        reply("\(short) (\(build))")
    }
}
