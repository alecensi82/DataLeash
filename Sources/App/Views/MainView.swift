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

    /// Colore dell'icona nella barra laterale: uno per gruppo.
    var tint: Color {
        switch self {
        case .profiles, .automation, .limits: return Theme.upload
        case .settings: return .secondary
        default: return Theme.brand
        }
    }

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
                        ForEach(items) { s in
                            Label { Text(s.title) } icon: {
                                Image(systemName: s.symbol).foregroundStyle(section == s ? Color.primary : s.tint)
                            }
                            .tag(s)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .safeAreaInset(edge: .bottom) { sidebarFooter }
        } detail: {
            // Lo spazio è quello della finestra: senza questo vincolo un elenco lungo impone
            // la propria altezza e spinge barra laterale e contenuto sotto la barra del titolo.
            GeometryReader { geo in
                detail.frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
            .groupBoxStyle(CardGroupBoxStyle())
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle((section ?? .overview).title)
        }
        .tint(Theme.brand)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { powerSwitch }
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

    @ViewBuilder private var detail: some View {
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

    /// Interruttore generale, con lo stato scritto.
    private var powerSwitch: some View {
        HStack(spacing: 8) {
            Text(model.isActive ? "Accesa" : "Spenta")
                .font(.callout.weight(.medium))
                .foregroundStyle(model.isActive ? Theme.allowed : .secondary)
            Toggle("DataLeash", isOn: Binding(get: { model.isActive }, set: { model.setActive($0) }))
                .toggleStyle(SolidSwitchStyle(tint: Theme.allowed))
                .labelsHidden()
        }
        .padding(.horizontal, 10)
        .fixedSize()
        .help(model.isActive ? "Spegni DataLeash" : "Accendi DataLeash")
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
            Text(model.health == .ok ? (model.isActive ? "Accesa: filtro attivo" : "Spenta: conta soltanto") : "Filtro non attivo")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(12)
    }
}
