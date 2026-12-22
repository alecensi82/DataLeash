import SwiftUI
import Charts

struct StatsView: View {
    @EnvironmentObject var model: AppModel
    @State private var period: StatsPeriod = .month30
    @State private var filter: UsageFilter = .all
    @State private var operatorID: String? = nil

    private struct DayPoint: Identifiable {
        let id = UUID()
        let date: Date
        let direction: String
        let megabytes: Double
    }

    private var totals: [(key: String, counter: ByteCounter)] {
        model.totals(for: period, operatorID: operatorID)
            .map { (key: $0.key, counter: filter.apply($0.value)) }
            .filter { !$0.counter.isZero }
            .sorted { $0.counter.total > $1.counter.total }
    }

    private var grandTotal: ByteCounter {
        totals.reduce(ByteCounter()) { $0 + $1.counter }
    }

    private var chartPoints: [DayPoint] {
        let (start, end) = model.dateRange(for: period == .session || period == .today ? .week : period)
        return model.usage.daily(from: start, to: end, operatorID: operatorID).flatMap { day -> [DayPoint] in
            let c = filter.apply(day.counter)
            return [
                DayPoint(date: day.date, direction: "Scaricati", megabytes: Double(c.bytesIn) / 1_000_000),
                DayPoint(date: day.date, direction: "Inviati", megabytes: Double(c.bytesOut) / 1_000_000),
            ]
        }
    }

    var body: some View {
        let points = chartPoints
        let unit = (points.map(\.megabytes).max() ?? 0) >= 1_000 ? "GB" : "MB"
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    SectionHeader(title: "Statistiche", subtitle: subtitle)
                    Button {
                        model.exportCSV()
                    } label: {
                        Label("Esporta CSV", systemImage: "square.and.arrow.up")
                    }
                }
                HStack {
                    Picker("Periodo", selection: $period) {
                        ForEach(StatsPeriod.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Picker("Conteggio", selection: $filter) {
                        ForEach(UsageFilter.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                    Picker("Operatore", selection: $operatorID) {
                        Text("Tutti gli operatori").tag(String?.none)
                        ForEach(model.sortedOperators) { op in
                            Label(op.displayName, systemImage: op.symbol).tag(String?.some(op.id))
                        }
                        Text("Non riconosciuto").tag(String?.some(NetOperator.unknownID))
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }

                HStack(alignment: .top, spacing: 12) {
                    StatCard(title: "Scaricati", value: Bytes.format(grandTotal.bytesIn), symbol: "arrow.down.circle", tint: Theme.download)
                    StatCard(title: "Inviati", value: Bytes.format(grandTotal.bytesOut), symbol: "arrow.up.circle", tint: Theme.upload)
                    StatCard(title: "Totale", value: Bytes.format(grandTotal.total),
                             subtitle: "Accesa \(Bytes.short(model.totals(for: period, operatorID: operatorID).values.reduce(ByteCounter(), +).on)) · spenta \(Bytes.short(model.totals(for: period, operatorID: operatorID).values.reduce(ByteCounter(), +).off))",
                             symbol: "sum", tint: .secondary)
                }

                GroupBox {
                    Chart(points) { point in
                        BarMark(x: .value("Giorno", point.date, unit: .day),
                                y: .value(unit, point.megabytes / (unit == "GB" ? 1_000 : 1)))
                            .foregroundStyle(by: .value("Direzione", point.direction))
                    }
                    .chartForegroundStyleScale(["Scaricati": Theme.download, "Inviati": Theme.upload])
                    .chartYAxisLabel(unit)
                    .frame(height: 220)
                    .padding(8)
                } label: {
                    Text(period == .session || period == .today ? "Ultimi 7 giorni" : "Consumo giornaliero")
                }

                GroupBox {
                    VStack(spacing: 0) {
                        HStack {
                            Text("App").frame(maxWidth: .infinity, alignment: .leading)
                            Text("Scaricati").frame(width: 90, alignment: .trailing)
                            Text("Inviati").frame(width: 90, alignment: .trailing)
                            Text("Totale").frame(width: 90, alignment: .trailing)
                            Text("%").frame(width: 50, alignment: .trailing)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                        Divider()
                        if totals.isEmpty {
                            Text("Nessun dato per questo periodo.")
                                .foregroundStyle(.secondary)
                                .padding(20)
                        }
                        ForEach(totals, id: \.key) { item in
                            HStack {
                                HStack(spacing: 8) {
                                    AppIconView(key: item.key, size: 18)
                                    Text(model.knownApps[item.key]?.name ?? AppCatalog.shared.displayName(for: item.key, fallback: item.key))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Text(Bytes.short(item.counter.bytesIn)).frame(width: 90, alignment: .trailing)
                                Text(Bytes.short(item.counter.bytesOut)).frame(width: 90, alignment: .trailing)
                                Text(Bytes.short(item.counter.total)).frame(width: 90, alignment: .trailing).bold()
                                Text(percent(item.counter.total)).frame(width: 50, alignment: .trailing).foregroundStyle(.secondary)
                            }
                            .font(.callout)
                            .monospacedDigit()
                            .padding(.vertical, 5)
                            Divider()
                        }
                    }
                } label: {
                    Text("Per app")
                }
            }
            .padding(24)
        }
    }

    private var subtitle: String {
        let (s, e) = model.dateRange(for: period)
        if period == .session && model.session.start == nil { return "Nessuna sessione: accendi DataLeash per iniziarne una." }
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = period == .session ? .short : .none
        return period == .today ? "Oggi" : "\(df.string(from: s)) – \(df.string(from: e))"
    }

    private func percent(_ value: Int64) -> String {
        guard grandTotal.total > 0 else { return "—" }
        return String(format: "%.0f%%", Double(value) / Double(grandTotal.total) * 100)
    }
}
