import AppKit
import SwiftUI
import Foundation
import Security
import os

/// Aggiornamenti dalle Release di GitHub: cerca l'ultima versione, scarica lo zip,
/// verifica che sia firmato dallo stesso team e sostituisce l'app.
/// Al riavvio la nuova app aggiorna da sola anche il filtro di rete (ExtensionManager).
@MainActor
final class Updater: ObservableObject {
    static let repo = "alecensi82/DataLeash"
    static let projectURL = URL(string: "https://github.com/\(repo)")!
    static let teamID = "9F246H82T6"

    struct Release { let version: String; let zipURL: URL; let pageURL: URL; let notes: String }

    enum State: Equatable {
        case idle, checking, upToDate, available(String), installing, failed(String)
    }

    @Published var state: State = .idle
    @Published var lastChecked: Date?
    @AppStorage("autoUpdateCheck") var autoCheck = true
    /// Installa da sola le versioni nuove, quando `canInstallNow` lo permette.
    @AppStorage("autoUpdateInstall") var autoInstall = true
    /// Versione che si sta installando da sola: al riavvio serve per avvisare che l'aggiornamento è riuscito.
    @AppStorage("pendingUpdateVersion") private var pendingVersion = ""
    @AppStorage("notifiedUpdateVersion") private var notifiedVersion = ""

    /// Chiamato quando un controllo automatico trova una versione nuova (per la notifica).
    var onNewVersion: ((String) -> Void)?
    /// Chiamato al primo avvio dopo un'installazione automatica riuscita.
    var onUpdated: ((String) -> Void)?
    /// Dice se è un buon momento per riavviare l'app (nessuna finestra aperta, rete non a consumo…).
    var canInstallNow: (() -> Bool)?

    private(set) var release: Release?
    private var timer: Timer?
    private var installTimer: Timer?
    /// Versione la cui installazione automatica è fallita: si riprova solo a mano o al prossimo avvio.
    private var failedVersion: String?
    private let log = Logger(subsystem: "DataLeash", category: "updater")

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var releaseNotes: String? { release?.notes }

    func start() {
        if !pendingVersion.isEmpty {
            if pendingVersion == currentVersion { onUpdated?(currentVersion) }
            pendingVersion = ""
        }
        Task {
            try? await Task.sleep(for: .seconds(20))
            if self.autoCheck { await self.check(silent: true) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if self?.autoCheck == true { await self?.check(silent: true) }
            }
        }
        // Se la versione nuova è stata trovata in un momento non adatto, riprova ogni minuto.
        installTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.installIfPossible() }
        }
    }

    private func installIfPossible() async {
        guard autoCheck, autoInstall, case .available(let version) = state,
              version != failedVersion, canInstallNow?() == true else { return }
        log.notice("Installazione automatica della versione \(version, privacy: .public)")
        await install(automatic: true)
    }

    func check(silent: Bool = false) async {
        if case .installing = state { return }
        state = .checking
        do {
            var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 20
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String,
                  let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
                  let assets = json["assets"] as? [[String: Any]],
                  let zip = assets.first(where: { ($0["name"] as? String)?.hasSuffix(".zip") == true }),
                  let zipURL = (zip["browser_download_url"] as? String).flatMap(URL.init(string:))
            else { throw UpdateError("Nessuna release trovata") }
            let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            lastChecked = Date()
            if Self.isNewer(version, than: currentVersion) {
                release = Release(version: version, zipURL: zipURL, pageURL: page,
                                  notes: json["body"] as? String ?? "")
                state = .available(version)
                if silent {
                    await installIfPossible()
                    // Avvisa solo se l'aggiornamento non è partito da solo.
                    if state != .installing && notifiedVersion != version {
                        notifiedVersion = version
                        onNewVersion?(version)
                    }
                }
            } else {
                state = .upToDate
            }
        } catch {
            state = silent ? .idle : .failed(error.localizedDescription)
        }
    }

    func openReleasePage() {
        NSWorkspace.shared.open(release?.pageURL ?? URL(string: "https://github.com/\(Self.repo)/releases")!)
    }

    func install(automatic: Bool = false) async {
        guard let release, state != .installing else { return }
        state = .installing
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("DataLeashUpdate-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            let (file, resp) = try await URLSession.shared.download(from: release.zipURL)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("Download non riuscito") }
            let zip = tmp.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: file, to: zip)
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, tmp.path])
            guard let newApp = try FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)
                .first(where: { $0.pathExtension == "app" }) else { throw UpdateError("Archivio non valido") }
            try Self.verifySignature(newApp)
            // Deve essere proprio DataLeash nella versione annunciata: altrimenti si ripeterebbe all'infinito.
            let info = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist"))
            guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  info?["CFBundleShortVersionString"] as? String == release.version
            else { throw UpdateError("Il file scaricato non corrisponde alla versione \(release.version)") }
            // Durante il download l'utente può aver aperto una finestra: in quel caso rimanda.
            if automatic && canInstallNow?() != true {
                state = .available(release.version)
                return
            }

            AppModel.shared.saveNow()
            let current = Bundle.main.bundleURL
            _ = try FileManager.default.replaceItemAt(current, withItemAt: newApp)
            if automatic { pendingVersion = release.version }
            // Riavvia la nuova versione dopo che questa si è chiusa.
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", current.path]
            try p.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
        } catch {
            log.error("Aggiornamento non riuscito: \(error.localizedDescription, privacy: .public)")
            if automatic {
                // Lascia disponibile l'installazione a mano.
                failedVersion = release.version
                state = .available(release.version)
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: - Utilità

    struct UpdateError: LocalizedError {
        let message: String
        init(_ m: String) { message = m }
        var errorDescription: String? { message }
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError("Estrazione non riuscita") }
    }

    /// L'aggiornamento (app ed estensione incluse) deve essere firmato da un certificato Apple dello stesso team.
    static func verifySignature(_ url: URL) throws {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let reqText = "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\"" as CFString
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(reqText, [], &requirement) == errSecSuccess,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
        else { throw UpdateError("Firma dell'aggiornamento non valida") }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// Sezione "Aggiornamenti" (Impostazioni).
struct UpdateSection: View {
    @ObservedObject var updater: Updater

    var body: some View {
        LabeledContent("Versione installata", value: updater.currentVersion)
        HStack {
            switch updater.state {
            case .available(let v):
                Label("Disponibile la versione \(v)", systemImage: "arrow.down.circle.fill")
                    .foregroundStyle(Theme.brand)
                Spacer()
                Button("Novità") { updater.openReleasePage() }
                Button("Installa e riavvia") { Task { await updater.install() } }
                    .buttonStyle(.borderedProminent)
            case .installing:
                ProgressView().controlSize(.small)
                Text("Installazione dell'aggiornamento…")
                Spacer()
            default:
                Button("Cerca aggiornamenti") { Task { await updater.check() } }
                    .disabled(updater.state == .checking)
                if updater.state == .checking { ProgressView().controlSize(.small) }
                if updater.state == .upToDate {
                    Label("DataLeash è aggiornata", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.allowed)
                } else if case .failed(let msg) = updater.state {
                    Text(msg).foregroundStyle(Theme.blocked).font(.caption)
                }
                Spacer()
            }
        }
        Toggle("Controlla automaticamente gli aggiornamenti", isOn: $updater.autoCheck)
        Toggle(isOn: $updater.autoInstall) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Installa automaticamente")
                Text("DataLeash si aggiorna e si riavvia da sola quando le sue finestre sono chiuse e non sei su una rete a consumo.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(!updater.autoCheck)
        if let d = updater.lastChecked {
            Text("Ultimo controllo: \(DateFormatter.localizedString(from: d, dateStyle: .short, timeStyle: .short))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
