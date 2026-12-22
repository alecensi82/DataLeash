import SwiftUI

enum MainSection: String, CaseIterable, Identifiable {
    case overview, speed, home, apps, stats, operators, profiles, automation, limits, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Panoramica"
        case .speed: return "Velocità"
        case .home: return "Rete di casa"
        case .apps: return "App"
        case .stats: return "Statistiche"
        case .operators: return "Operatori"
        case .profiles: return "Profili"
        case .automation: return "Automazione"
        case .limits: return "Limiti"
        case .settings: return "Impostazioni"
        }
    }

    static let groups: [(String, [MainSection])] = [
        ("Monitoraggio", [.overview, .apps, .stats, .speed, .home, .operators]),
        ("Controllo", [.profiles, .automation, .limits]),
        ("DataLeash", [.settings]),
    ]

    var symbol: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.67percent"
        case .speed: return "speedometer"
        case .home: return "wifi.router"
        case .apps: return "square.grid.2x2"
        case .stats: return "chart.bar.xaxis"
        case .operators: return "antenna.radiowaves.left.and.right"
        case .profiles: return "person.crop.rectangle.stack"
        case .automation: return "wand.and.stars"
        case .limits: return "hand.raised"
        case .settings: return "gearshape"
        }
    }
}

struct MainView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var section: MainSection? = .overview

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                ForEach(MainSection.groups, id: \.0) { title, items in
                    Section(title) {
                        ForEach(items) { s in Label(s.title, systemImage: s.symbol).tag(s) }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .safeAreaInset(edge: .bottom) { sidebarFooter }
        } detail: {
            Group {
                switch section ?? .overview {
                case .overview: OverviewView(section: $section)
                case .speed: SpeedView()
                case .home: HomeNetworkView(lan: model.lan)
                case .apps: AppsView()
                case .stats: StatsView()
                case .operators: OperatorsView()
                case .profiles: ProfilesView()
                case .automation: AutomationView()
                case .limits: LimitsView()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .groupBoxStyle(CardGroupBoxStyle())
            .background(Theme.canvas)
        }
        .navigationTitle("DataLeash")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: Binding(get: { model.isActive }, set: { model.setActive($0) })) {
                    Text(model.isActive ? "Accesa" : "Spenta")
                }
                .toggleStyle(.switch)
                .tint(Theme.allowed)
                .help("Accendi o spegni DataLeash")
            }
        }
        .sheet(isPresented: $model.showWelcome) {
            WelcomeView()
                .environmentObject(model)
        }
        .onAppear {
            model.openWindowAction = { openWindow(id: "main") }
            consumeRequestedSection()
        }
        .onChange(of: model.requestedSection) { _ in consumeRequestedSection() }
    }

    private func consumeRequestedSection() {
        if let s = model.requestedSection {
            section = s
            model.requestedSection = nil
        }
    }

    private var sidebarFooter: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.health == .ok ? (model.isActive ? Theme.allowed : Color.secondary) : Theme.warning)
                .frame(width: 8, height: 8)
            Text(model.health == .ok ? (model.isActive ? "Accesa: filtro attivo" : "Spenta: conta soltanto") : "Filtro da configurare")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(12)
    }
}
