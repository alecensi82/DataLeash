import Foundation
import NetworkExtension
import SystemExtensions
import os

/// Installa l'estensione di sistema (OSSystemExtensionRequest) e configura il filtro (NEFilterManager).
final class ExtensionManager: NSObject, ObservableObject, OSSystemExtensionRequestDelegate {
    enum Status: Equatable {
        case unknown
        case notInstalled
        case activating
        case waitingApproval
        case active
        case failed(String)

        var label: String {
            switch self {
            case .unknown: return "Verifica in corso…"
            case .notInstalled: return "Non installata"
            case .activating: return "Installazione…"
            case .waitingApproval: return "In attesa di approvazione"
            case .active: return "Attiva"
            case .failed(let msg): return "Errore: \(msg)"
            }
        }
    }

    @Published private(set) var status: Status = .unknown
    @Published private(set) var filterEnabled = false
    @Published private(set) var filterConfigured = false
    @Published private(set) var lastError: String?

    let filterBundleID: String
    /// Build dell'estensione attiva, per sapere con quale nome contattarla.
    var onInstalledBuild: ((String) -> Void)?
    private let log = Logger(subsystem: "DataLeash", category: "extension")
    private var activationRequest: OSSystemExtensionRequest?
    private var deactivationRequest: OSSystemExtensionRequest?
    private var enableFilterAfterActivation = true

    override init() {
        let info = Bundle.main.infoDictionary ?? [:]
        filterBundleID = info["DLFilterBundleID"] as? String
            ?? ((Bundle.main.bundleIdentifier ?? "com.alessandrocensi.DataLeash") + ".Filter")
        super.init()
        NotificationCenter.default.addObserver(forName: .NEFilterConfigurationDidChange,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.refreshFilter()
        }
    }

    /// CFBundleVersion dell'estensione contenuta nell'app.
    var embeddedVersion: String {
        let url = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/SystemExtensions/\(filterBundleID).systemextension")
        return Bundle(url: url)?.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }

    var isReady: Bool { status == .active && filterEnabled }

    #if SNAPSHOT
    func markReadyForSnapshot() { status = .active; filterEnabled = true }
    #endif

    func refresh() {
        refreshFilter()
        let request = OSSystemExtensionRequest.propertiesRequest(forExtensionWithIdentifier: filterBundleID, queue: .main)
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    /// Installa (o aggiorna) l'estensione e poi abilita il filtro.
    func install() {
        lastError = nil
        status = .activating
        enableFilterAfterActivation = true
        let request = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: filterBundleID, queue: .main)
        request.delegate = self
        activationRequest = request
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    /// Disabilita il filtro e rimuove l'estensione.
    func uninstall() {
        setFilterEnabled(false) { [weak self] in
            guard let self else { return }
            let request = OSSystemExtensionRequest.deactivationRequest(forExtensionWithIdentifier: self.filterBundleID, queue: .main)
            request.delegate = self
            self.deactivationRequest = request
            OSSystemExtensionManager.shared.submitRequest(request)
        }
    }

    // MARK: - Filtro

    func refreshFilter() {
        let manager = NEFilterManager.shared()
        manager.loadFromPreferences { [weak self] error in
            DispatchQueue.main.async {
                if let error { self?.log.error("loadFromPreferences: \(error.localizedDescription, privacy: .public)") }
                self?.filterConfigured = manager.providerConfiguration != nil
                self?.filterEnabled = manager.isEnabled
            }
        }
    }

    func setFilterEnabled(_ enabled: Bool, completion: (() -> Void)? = nil) {
        let manager = NEFilterManager.shared()
        manager.loadFromPreferences { [weak self] loadError in
            DispatchQueue.main.async {
                guard let self else { return }
                if let loadError { self.log.error("load: \(loadError.localizedDescription, privacy: .public)") }
                if enabled {
                    // Sempre nuova: quella salvata ricorda la firma dell'estensione con cui è nata e, se
                    // la firma cambia, al riavvio del Mac macOS rifiuta di avviare il filtro.
                    let config = NEFilterProviderConfiguration()
                    config.filterSockets = true
                    config.filterPackets = false
                    config.filterDataProviderBundleIdentifier = self.filterBundleID
                    manager.providerConfiguration = config
                    manager.localizedDescription = "DataLeash"
                } else if manager.providerConfiguration == nil {
                    completion?()
                    return
                }
                manager.isEnabled = enabled
                manager.saveToPreferences { saveError in
                    DispatchQueue.main.async {
                        if let saveError {
                            self.log.error("saveToPreferences: \(saveError.localizedDescription, privacy: .public)")
                            self.lastError = saveError.localizedDescription
                        }
                        self.refreshFilter()
                        completion?()
                    }
                }
            }
        }
    }

    private var lastRestart = Date.distantPast

    /// Disattiva e riattiva la configurazione del filtro: NetworkExtension riavvia il provider
    /// (rimedio se l'estensione non risponde). Al massimo una volta al minuto, salvo `force`.
    func restartFilter(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastRestart) > 60 else { return }
        lastRestart = Date()
        log.notice("Riavvio del filtro")
        setFilterEnabled(false) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self?.setFilterEnabled(true)
            }
        }
    }

    // MARK: - OSSystemExtensionRequestDelegate

    func request(_ request: OSSystemExtensionRequest,
                 actionForReplacingExtension existing: OSSystemExtensionProperties,
                 withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction {
        log.notice("Sostituzione estensione \(existing.bundleShortVersion, privacy: .public) -> \(ext.bundleShortVersion, privacy: .public)")
        return .replace
    }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        status = .waitingApproval
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        if request === deactivationRequest {
            deactivationRequest = nil
            status = .notInstalled
            return
        }
        if request === activationRequest {
            activationRequest = nil
            if result == .willCompleteAfterReboot {
                status = .failed("Riavvia il Mac per completare l'installazione")
                return
            }
            status = .active
            if enableFilterAfterActivation {
                setFilterEnabled(true)
            }
        }
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        log.error("Richiesta estensione fallita: \(error.localizedDescription, privacy: .public)")
        if request === activationRequest || request === deactivationRequest {
            activationRequest = nil
            deactivationRequest = nil
            lastError = error.localizedDescription
            status = .failed(error.localizedDescription)
        } else if status == .unknown {
            status = .notInstalled
        }
    }

    func request(_ request: OSSystemExtensionRequest, foundProperties properties: [OSSystemExtensionProperties]) {
        guard activationRequest == nil else { return }
        let mine = properties.filter { $0.bundleIdentifier == filterBundleID && !$0.isUninstalling }
        if let enabled = mine.first(where: { $0.isEnabled }) {
            status = .active
            onInstalledBuild?(enabled.bundleVersion)
            // Estensione installata più vecchia di quella nel bundle: aggiornala.
            if enabled.bundleVersion != embeddedVersion {
                log.notice("Aggiorno estensione \(enabled.bundleVersion, privacy: .public) -> \(self.embeddedVersion, privacy: .public)")
                enableFilterAfterActivation = false
                let request = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: filterBundleID, queue: .main)
                request.delegate = self
                activationRequest = request
                OSSystemExtensionManager.shared.submitRequest(request)
            }
        } else if mine.contains(where: { $0.isAwaitingUserApproval }) {
            status = .waitingApproval
        } else {
            status = .notInstalled
        }
    }
}
