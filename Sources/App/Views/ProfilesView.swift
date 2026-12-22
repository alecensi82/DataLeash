import SwiftUI

struct ProfilesView: View {
    @EnvironmentObject var model: AppModel
    @State private var selection: UUID?
    @State private var search = ""

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                List(selection: $selection) {
                    ForEach(model.settings.profiles) { p in
                        HStack {
                            Text(p.name)
                            Spacer()
                            if p.id == model.settings.currentProfileID {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.brand)
                            }
                            Text("\(p.allowed.count) app").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .tag(p.id)
                    }
                }
                Divider()
                HStack(spacing: 2) {
                    Button { selection = model.addProfile() } label: { Image(systemName: "plus") }.help("Nuovo profilo")
                    Button {
                        if let s = selection { model.deleteProfile(s); selection = model.settings.profiles.first?.id }
                    } label: { Image(systemName: "minus") }
                        .help("Elimina profilo")
                        .disabled(model.settings.profiles.count <= 1 || selection == nil)
                    Button {
                        if let p = model.profile(id: selection) { selection = model.addProfile(name: p.name + " (copia)", copying: p) }
                    } label: { Image(systemName: "plus.square.on.square") }
                        .disabled(selection == nil)
                        .help("Duplica")
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(8)
            }
            .frame(width: 220)

            Divider()

            if let id = selection, let profile = model.profile(id: id) {
                editor(profile)
            } else {
                Text("Seleziona un profilo")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { if selection == nil { selection = model.settings.currentProfileID } }
    }

    private func editor(_ profile: Profile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Profili", subtitle: "Ogni profilo ha il suo elenco di app consentite quando DataLeash è accesa.")
            HStack {
                TextField("Nome", text: Binding(
                    get: { model.profile(id: profile.id)?.name ?? "" },
                    set: { model.renameProfile(profile.id, to: $0) }))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                if profile.id == model.settings.currentProfileID {
                    Label("In uso", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.brand)
                } else {
                    Button("Usa questo profilo") { model.selectProfile(profile.id) }
                }
                Spacer()
                TextField("Cerca", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
            List {
                ForEach(model.sortedApps().filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { app in
                    Toggle(isOn: Binding(
                        get: { model.isAllowed(app.key, in: profile.id) },
                        set: { model.setAllowed(app.key, $0, in: profile.id) })) {
                        HStack(spacing: 8) {
                            AppIconView(key: app.key, size: 20)
                            Text(app.name)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.hairline))
        }
        .padding(24)
    }
}
