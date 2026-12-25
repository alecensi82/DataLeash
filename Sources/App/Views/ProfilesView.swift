import SwiftUI

struct ProfilesView: View {
    @EnvironmentObject var model: AppModel
    @State private var selection: UUID?
    @State private var search = ""
    @State private var confirmDelete = false

    var body: some View {
        Page {
            SectionIntro("Ogni profilo ha il suo elenco di app consentite quando DataLeash è accesa.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                ForEach(model.settings.profiles) { profileCard($0) }
                newProfileCard
            }
            if let id = selection, let profile = model.profile(id: id) { editor(profile) }
        }
        .onAppear { if selection == nil { selection = model.settings.currentProfileID } }
        .confirmationDialog("Eliminare il profilo «\(model.profile(id: selection)?.name ?? "")»?", isPresented: $confirmDelete) {
            Button("Elimina", role: .destructive) {
                if let s = selection { model.deleteProfile(s); selection = model.settings.currentProfileID ?? model.settings.profiles.first?.id }
            }
        }
    }

    private func profileCard(_ p: Profile) -> some View {
        let selected = p.id == selection, current = p.id == model.settings.currentProfileID
        return Button { selection = p.id } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    IconTile(symbol: "person.crop.rectangle.stack", tint: current ? Theme.allowed : Theme.upload, size: 30)
                    Spacer()
                    if current {
                        Text("In uso").font(Theme.status.weight(.semibold)).foregroundStyle(Theme.allowed)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Theme.allowed.opacity(0.14)))
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.name.isEmpty ? "Senza nome" : p.name).font(.headline).lineLimit(1)
                    Text(p.allowed.count == 1 ? "1 app consentita" : "\(p.allowed.count) app consentite").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 14)
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(selected ? Theme.brand : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var newProfileCard: some View {
        Button { selection = model.addProfile() } label: {
            VStack(spacing: 6) {
                Image(systemName: "plus").font(.title3.weight(.semibold))
                Text("Nuovo profilo").font(.callout)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 100)
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func editor(_ profile: Profile) -> some View {
        let apps = model.sortedApps().filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                TextField("Nome", text: Binding(
                    get: { model.profile(id: profile.id)?.name ?? "" },
                    set: { model.renameProfile(profile.id, to: $0) }))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 200)
                if profile.id != model.settings.currentProfileID {
                    Button("Usa questo profilo") { model.selectProfile(profile.id) }.fixedSize()
                }
                Menu {
                    Button("Duplica") { selection = model.addProfile(name: profile.name + " (copia)", copying: profile) }
                    Button("Elimina…", role: .destructive) { confirmDelete = true }
                        .disabled(model.settings.profiles.count <= 1)
                } label: { Image(systemName: "ellipsis") }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Altre opzioni per il profilo")
                Spacer(minLength: 4)
                SearchField(prompt: "Cerca app", text: $search).frame(maxWidth: 180)
            }
            Divider()
            if apps.isEmpty {
                Text("Nessuna app corrisponde.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 24)], spacing: 10) {
                ForEach(apps) { app in
                    Toggle(isOn: Binding(
                        get: { model.isAllowed(app.key, in: profile.id) },
                        set: { model.setAllowed(app.key, $0, in: profile.id) })) {
                        HStack(spacing: 9) {
                            AppIconView(key: app.key, size: 24)
                            Text(app.name).lineLimit(1)
                        }
                    }
                    .toggleStyle(TrailingSwitchStyle(tint: Theme.allowedFill))
                    .frame(height: 28)
                    .help(app.name)
                }
            }
        }
        .card()
    }
}
