import AppKit
import SwiftUI
import Foundation
import Security

/// Aggiornamenti dalle Release di GitHub: cerca l'ultima versione, scarica lo zip,
/// verifica che sia firmato dallo stesso team e sostituisce l'app.
/// Al riavvio la nuova app aggiorna da sola anche il filtro di rete (ExtensionManager).
@MainActor
final class Updater: ObservableObject {
    static let repo = "alecensi82/DataLeash"
    static let teamID = "9F246H82T6"

    struct Release { let version: String; let zipURL: URL; let pageURL: URL; let notes: String }

    enum State: Equatable {
        case idle, checking, upToDate, available(String), installing, failed(String)
    }

    @Published var state: State = .idle
    @Published var lastChecked: Date?
    @AppStorage("autoUpdateCheck") var autoCheck = true
    @AppStorage("notifiedUpdateVersion") private var notifiedVersion = ""

    /// Chiamato quando un controllo automatico trova una versione nuova (per la notifica).
    var onNewVersion: ((String) -> Void)?

    private(set) var release: Release?
    private var timer: Timer?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var releaseNotes: String? { release?.notes }

    func start() {
        Task {
            try? await Task.sleep(for: .seconds(20))
            if self.autoCheck { await self.check(silent: true) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if self?.autoCheck == true { await self?.check(silent: true) }
            }
        }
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
                if silent && notifiedVersion != version {
                    notifiedVersion = version
                    onNewVersion?(version)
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

    func install() async {
        guard let release else { return }
        state = .installing
        do {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("DataLeashUpdate-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            let (file, _) = try await URLSession.shared.download(from: release.zipURL)
            let zip = tmp.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: file, to: zip)
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, tmp.path])
            guard let newApp = try FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)
                .first(where: { $0.pathExtension == "app" }) else { throw UpdateError("Archivio non valido") }
            try Self.verifySignature(newApp)

            AppModel.shared.saveNow()
            let current = Bundle.main.bundleURL
            _ = try FileManager.default.replaceItemAt(current, withItemAt: newApp)
            // Riavvia la nuova versione dopo che questa si è chiusa.
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", current.path]
            try p.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
        } catch {
            state = .failed(error.localizedDescription)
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
        if let d = updater.lastChecked {
            Text("Ultimo controllo: \(DateFormatter.localizedString(from: d, dateStyle: .short, timeStyle: .short))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
