import SwiftUI
import Charts

/// Sezione "Velocità": velocità internet in tempo reale e test della velocità.
struct SpeedView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeader(title: "Velocità", subtitle: "Quanto sta usando la rete adesso e quanto è veloce la tua connessione.")
                LiveSpeedCard()
                SpeedTestCard(tester: model.speedTester)
                SpeedHistoryCard(tester: model.speedTester)
            }
            .padding(24)
        }
    }
}

// MARK: - Tempo reale

struct LiveSpeedCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("In tempo reale", systemImage: "waveform.path.ecg")
                    .font(.headline)
                Spacer()
                Text("Solo traffico internet · reti locali escluse")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 28) {
                rateBlock(title: "Download", symbol: "arrow.down", value: model.rateIn, color: Theme.download)
                rateBlock(title: "Upload", symbol: "arrow.up", value: model.rateOut, color: Theme.upload)
                Spacer()
            }
            Chart(model.rateHistory) { s in
                AreaMark(x: .value("Ora", s.date), y: .value("Mbps", s.bytesIn * 8 / 1_000_000), series: .value("Tipo", "Download"))
                    .foregroundStyle(Theme.download.opacity(0.18))
                LineMark(x: .value("Ora", s.date), y: .value("Mbps", s.bytesIn * 8 / 1_000_000), series: .value("Tipo", "Download"))
                    .foregroundStyle(Theme.download)
                LineMark(x: .value("Ora", s.date), y: .value("Mbps", s.bytesOut * 8 / 1_000_000), series: .value("Tipo", "Upload"))
                    .foregroundStyle(Theme.upload)
            }
            .chartYAxisLabel("Mbps")
            .chartXAxis(.hidden)
            .frame(height: 120)

            if !topApps.isEmpty {
                Divider()
                Text("App che stanno usando la rete").font(.subheadline.weight(.semibold))
                ForEach(topApps, id: \.0) { key, rate in
                    HStack(spacing: 8) {
                        AppIconView(key: key, size: 18)
                        Text(model.knownApps[key]?.name ?? AppCatalog.shared.displayName(for: key, fallback: key))
                            .lineLimit(1)
                        Spacer()
                        Text(Bytes.rate(rate)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var topApps: [(String, Double)] {
        model.appRates.filter { $0.value >= 1_000 }.sorted { $0.value > $1.value }.prefix(6).map { ($0.key, $0.value) }
    }

    private func rateBlock(title: String, symbol: String, value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(color)
            Text(Bytes.rate(value))
                .font(.system(size: 26, weight: .semibold))
                .monospacedDigit()
            Text("\(Bytes.mbps(value * 8 / 1_000_000)) Mbps")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

// MARK: - Test di velocità

struct SpeedTestCard: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var tester: SpeedTester
    @State private var confirmMetered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Test della velocità internet", systemImage: "speedometer")
                    .font(.headline)
                Spacer()
                if let server = tester.server {
                    Text("Server: \(server)").font(.caption).foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .center, spacing: 28) {
                SpeedGauge(mbps: gaugeValue, label: tester.phase.running ? tester.phase.label : "Mbps")
                    .frame(width: 190, height: 150)
                VStack(alignment: .leading, spacing: 12) {
                    resultRow("Ping", value: tester.pingMs.map { String(format: "%.0f ms", $0) },
                              detail: tester.jitterMs.map { String(format: "jitter %.1f ms", $0) }, active: tester.phase == .latency)
                    resultRow("Download", value: tester.downloadMbps.map { "\(Bytes.mbps($0)) Mbps" },
                              detail: nil, active: tester.phase == .download)
                    resultRow("Upload", value: tester.uploadMbps.map { "\(Bytes.mbps($0)) Mbps" },
                              detail: nil, active: tester.phase == .upload)
                }
                Spacer()
            }

            if tester.phase.running {
                ProgressView(value: tester.progress)
                    .tint(Theme.brand)
            }

            HStack(spacing: 12) {
                if tester.phase.running {
                    Button("Interrompi", role: .cancel) { tester.cancel() }
                } else {
                    Button {
                        if model.network.isExpensive { confirmMetered = true } else { startTest() }
                    } label: {
                        Label(tester.phase == .done ? "Ripeti il test" : "Avvia il test", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.brand)
                }
                VStack(alignment: .leading, spacing: 2) {
                    if case .failed(let msg) = tester.phase {
                        Text(msg).foregroundStyle(Theme.blocked)
                    } else if tester.bytesUsed > 0 {
                        Text("Dati usati dal test: \(Bytes.format(tester.bytesUsed))")
                    } else {
                        Text(model.network.isExpensive
                             ? "Rete a consumo: il test usa al massimo circa 100 MB."
                             : "Il test dura circa 20 secondi e su fibra può usare oltre 1 GB di dati.")
                    }
                    Text("Rete: \(networkLabel)")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .alert("Sei su una rete a consumo", isPresented: $confirmMetered) {
            Button("Avvia comunque") { startTest() }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Sulle reti a consumo il test si ferma a circa 40 MB in download e 40 MB in upload, quindi usa al massimo circa 100 MB del tuo piano.")
        }
    }

    private var gaugeValue: Double {
        switch tester.phase {
        case .download, .upload: return tester.liveMbps
        case .done: return tester.downloadMbps ?? 0
        default: return 0
        }
    }

    private var networkLabel: String {
        var parts = [model.network.interfaceLabel]
        if let op = model.currentOperator { parts.append(op.displayName) }
        return parts.joined(separator: " · ")
    }

    private func startTest() {
        tester.start(operatorName: model.currentOperator?.displayName, network: model.network.interfaceLabel,
                     metered: model.network.isExpensive)
    }

    private func resultRow(_ title: String, value: String?, detail: String?, active: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            if let value {
                Text(value).font(.system(size: 20, weight: .semibold)).monospacedDigit()
            } else if active {
                ProgressView().controlSize(.small)
            } else {
                Text("—").font(.title3).foregroundStyle(.tertiary)
            }
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Quadrante a semicerchio verde → giallo → rosso, come l'icona dell'app.
struct SpeedGauge: View {
    let mbps: Double
    let label: String

    /// Scala logaritmica: 0–1000 Mbps.
    private var fraction: Double {
        guard mbps > 0 else { return 0 }
        return min(log10(1 + mbps) / log10(1001), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height * 2 - 10)
            let center = CGPoint(x: geo.size.width / 2, y: size / 2 + 6)
            ZStack {
                ArcShape(start: 0, end: 1)
                    .stroke(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .frame(width: size - 14, height: size - 14)
                    .position(center)
                if fraction > 0 {
                    ArcShape(start: 0, end: fraction)
                        .stroke(Theme.download, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .frame(width: size - 14, height: size - 14)
                        .position(center)
                        .animation(.easeOut(duration: 0.3), value: fraction)
                }
                Needle(fraction: fraction)
                    .stroke(Color.primary, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: size - 50, height: size - 50)
                    .position(center)
                    .animation(.easeOut(duration: 0.3), value: fraction)
                Circle().fill(Color.primary).frame(width: 14, height: 14).position(center)
                VStack(spacing: 0) {
                    Text(Bytes.mbps(mbps))
                        .font(.system(size: 24, weight: .semibold))
                        .monospacedDigit()
                    Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                .position(x: center.x, y: center.y + 32)
            }
        }
    }
}

private struct ArcShape: Shape {
    let start: Double
    var end: Double
    var animatableData: Double {
        get { end }
        set { end = newValue }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2,
                 startAngle: .degrees(180 + 180 * start), endAngle: .degrees(180 + 180 * end), clockwise: false)
        return p
    }
}

private struct Needle: Shape {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let angle = Angle.degrees(180 + 180 * fraction).radians
        var p = Path()
        p.move(to: c)
        p.addLine(to: CGPoint(x: c.x + rect.width / 2 * cos(angle), y: c.y + rect.width / 2 * sin(angle)))
        return p
    }
}

// MARK: - Storico

struct SpeedHistoryCard: View {
    @ObservedObject var tester: SpeedTester

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Test precedenti", systemImage: "clock.arrow.circlepath").font(.headline)
                Spacer()
                if !tester.history.isEmpty {
                    Button("Cancella storico") { tester.deleteHistory() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
            if tester.history.isEmpty {
                Text("Qui compariranno i risultati dei test, con l'operatore usato: utile per confrontare fibra e SIM diverse.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text("Data"); Text("Operatore / rete"); Text("Download"); Text("Upload"); Text("Ping"); Text("Dati")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(tester.history) { r in
                        GridRow {
                            Text(r.date, format: .dateTime.day().month(.abbreviated).hour().minute())
                            Text([r.operatorName, r.network].compactMap { $0 }.joined(separator: " · ")).lineLimit(1)
                            Text("\(Bytes.mbps(r.downloadMbps)) Mbps").monospacedDigit()
                            Text("\(Bytes.mbps(r.uploadMbps)) Mbps").monospacedDigit()
                            Text(String(format: "%.0f ms", r.pingMs)).monospacedDigit()
                            Text(Bytes.short(r.bytesUsed)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
