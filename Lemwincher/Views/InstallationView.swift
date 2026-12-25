import SwiftUI
import UserNotifications

/// En haut d'« Autour de moi » : une version plus récente est prête.
struct UpdateCard: View {
    let release: UpdateWatch.Release

    var body: some View {
        let hasAltStore = UpdateWatch.shared.hasAltStore
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nouvelle version prête")
                    .font(.headline)
                if !release.news.isEmpty {
                    Text(release.news)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if hasAltStore {
                Link(destination: AltStore.page) {
                    WideLabel(title: "Installer avec AltStore", systemImage: "arrow.down.circle")
                }
                .primaryButton()
            } else {
                ShareLink(item: UpdateWatch.page) {
                    WideLabel(title: "M'envoyer le lien", systemImage: "square.and.arrow.up")
                }
                .secondaryButton()
            }
            Text(hasAltStore
                 ? "Touchez UPDATE dans AltStore, avec le Wi-Fi et LocalDevVPN. Vos données sont gardées."
                 : "À installer depuis le PC avec Sideloadly. Vos données sont gardées.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
        .accessibilityElement(children: .contain)
    }
}

/// En haut d'« Autour de moi », seulement quand l'installation arrive à sa fin.
struct RenewalCard: View {
    let renewal: Renewal

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(renewal.title)
                    .font(.headline)
                Text(renewal.advice)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AltStoreLink(wide: true)
                .secondaryButton()
        }
        .card()
    }
}

/// « Ouvrir AltStore » s'il est installé, sinon les étapes pour l'installer.
private struct AltStoreLink: View {
    var wide = false

    var body: some View {
        let installed = UpdateWatch.shared.hasAltStore
        let title = installed ? "Ouvrir AltStore" : "Se passer du PC avec AltStore"
        let symbol = installed ? "arrow.up.forward.app" : "wifi"
        Link(destination: installed ? AltStore.page : AltStore.guide) {
            if wide {
                WideLabel(title: title, systemImage: symbol)
            } else {
                Label(title, systemImage: symbol)
            }
        }
    }
}

/// Réglages › Installation : version, date de fin, mise à jour, rappels.
struct InstallationPage: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Signature.remindersKey) private var wantsReminders = true
    @State private var permission: UNAuthorizationStatus = .notDetermined
    @State private var searching = false
    @State private var answer: String? = nil

    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        let renewal = Renewal.current
        Form {
            Section {
                LabeledContent("Version", value: Self.version)
                if let renewal {
                    if let end = renewal.end {
                        LabeledContent(Signature.byAltStore ? "S'ouvre au moins jusqu'au" : "S'ouvre jusqu'au",
                                       value: Signature.day(end))
                        LabeledContent("Il reste", value: Signature.left(end))
                    } else {
                        Text(renewal.title)
                    }
                }
            } footer: {
                if let renewal { Text(renewal.advice) }
            }

            Section {
                if let release = UpdateWatch.shared.available {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nouvelle version prête").font(.headline)
                        if !release.news.isEmpty {
                            Text(release.news).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if UpdateWatch.shared.hasAltStore {
                        Link(destination: AltStore.page) {
                            Label("Installer avec AltStore", systemImage: "arrow.down.circle")
                        }
                    } else {
                        ShareLink(item: UpdateWatch.page) {
                            Label("M'envoyer le lien", systemImage: "square.and.arrow.up")
                        }
                    }
                } else {
                    Button {
                        Task { await search() }
                    } label: {
                        LabeledContent {
                            if searching { ProgressView() } else if let answer { Text(answer) }
                        } label: {
                            Label("Chercher une nouvelle version", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(searching)
                }
                // « Installer avec AltStore » ouvre déjà la même page.
                if UpdateWatch.shared.available == nil || !UpdateWatch.shared.hasAltStore { AltStoreLink() }
            }

            if renewal != nil {
                Section {
                    Toggle(isOn: reminders) {
                        Label("Me rappeler de la renouveler", systemImage: "bell")
                    }
                    if permission == .denied {
                        Button("Autoriser les notifications") { openNotificationSettings() }
                    }
                } footer: {
                    Text("Avec un identifiant Apple gratuit, l'iPhone n'ouvre une app que 7 jours. La renouveler garde tout ce qu'elle contient : ne la supprimez pas.")
                }
            }
        }
        .navigationTitle("Installation")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            permission = await Notifier.permission()
        }
    }

    private var reminders: Binding<Bool> {
        Binding {
            wantsReminders && permission != .denied && permission != .notDetermined
        } set: { on in
            wantsReminders = on
            Task {
                if on {
                    await Notifier.requestPermission()
                    permission = await Notifier.permission()
                }
                Signature.planReminders()
            }
        }
    }

    private func search() async {
        searching = true
        answer = nil
        let reached = await UpdateWatch.shared.look(force: true)
        searching = false
        answer = reached ? "À jour" : "Pas de réponse"
    }

    private func openNotificationSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
