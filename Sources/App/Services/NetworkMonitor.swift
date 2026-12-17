import Foundation
import Network
import CoreWLAN
import CoreLocation

/// Stato della rete: costosa (hotspot), dati ridotti, interfaccia, SSID.
final class NetworkMonitor: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var isConnected = false
    @Published private(set) var isExpensive = false
    @Published private(set) var isConstrained = false
    @Published private(set) var interfaceLabel = "—"
    @Published private(set) var ssid: String?
    /// Interfaccia fisica principale (esclude VPN/utun), per il rilevamento dell'operatore.
    private(set) var primaryInterface: NWInterface?
    @Published private(set) var interfaceName = ""
    @Published private(set) var locationStatus: CLAuthorizationStatus = .notDetermined

    /// Chiamato quando cambia qualcosa di rilevante per gli automatismi.
    var onChange: (() -> Void)?

    private let monitor = NWPathMonitor()
    private let locationManager = CLLocationManager()
    private var lastSignature = ""
    private var timer: Timer?

    var locationAuthorized: Bool {
        locationStatus == .authorizedAlways || locationStatus == .authorized
    }

    func start() {
        locationManager.delegate = self
        locationStatus = locationManager.authorizationStatus
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.update(path) }
        }
        monitor.start(queue: DispatchQueue(label: "DataLeash.path"))
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.refreshSSID()
        }
    }

    func requestLocationPermission() {
        locationManager.requestWhenInUseAuthorization()
    }

    private func update(_ path: NWPath) {
        isConnected = path.status == .satisfied
        isExpensive = path.isExpensive
        isConstrained = path.isConstrained
        primaryInterface = path.availableInterfaces.first { $0.type != .other && $0.type != .loopback }
        interfaceName = primaryInterface?.name ?? ""
        if path.usesInterfaceType(.wifi) {
            interfaceLabel = "Wi-Fi"
        } else if path.usesInterfaceType(.wiredEthernet) {
            interfaceLabel = "Ethernet"
        } else if path.usesInterfaceType(.cellular) {
            interfaceLabel = "Cellulare"
        } else if path.status == .satisfied {
            interfaceLabel = path.availableInterfaces.first?.name ?? "Altro"
        } else {
            interfaceLabel = "Nessuna connessione"
        }
        refreshSSID()
    }

    func refreshSSID() {
        let current = CWWiFiClient.shared().interface()?.ssid()
        if current != ssid { ssid = current }
        emitIfChanged()
    }

    /// Firma della rete fisica: cambia quando cambia la connessione (interfaccia, Wi-Fi, costo).
    var networkSignature: String {
        "\(interfaceName)|\(ssid ?? "")|\(isExpensive ? "exp" : "std")"
    }

    private func emitIfChanged() {
        let signature = "\(isConnected)|\(isExpensive)|\(isConstrained)|\(interfaceLabel)|\(ssid ?? "")"
        guard signature != lastSignature else { return }
        lastSignature = signature
        onChange?()
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            self.locationStatus = manager.authorizationStatus
            self.refreshSSID()
        }
    }
}
