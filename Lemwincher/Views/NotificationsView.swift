import SwiftUI
import UserNotifications

/// Réglages › Notifications : ce qui les empêche d'arriver app fermée, une vérification à heure fixe, un essai.
struct NotificationsPage: View {
    @Environment(\.scenePhase) private var scenePhase
    /// nil : pas encore demandé à iOS.
    @State private var permission: UNAuthorizationStatus? = nil
    /// « Actualisation en arrière-plan », dans les réglages de l'iPhone.
    @State private var canWakeUp = true
    @State private var trying = false

    private static let shortcuts = URL(string: "shortcuts://")!

    var body: some View {
        Form {
            if let permission, permission != .authorized {
                Section {
                    TroubleLabel(text: "Les notifications ne sont pas autorisées.")
                    Button("Autoriser les notifications") { allow(asked: permission != .notDetermined) }
                }
            }

            Section {
                LabeledContent("Dernière vérification", value: AwayCheck.last.map { Fmt.ago($0) } ?? "Pas encore")
                if !canWakeUp {
                    TroubleLabel(text: "L'actualisation en arrière-plan est coupée.")
                    Button("Ouvrir les réglages de l'iPhone") { open(UIApplication.openSettingsURLString) }
                }
            } header: {
                Text("App fermée")
            } footer: {
                Text("L'iPhone réveille l'app quand il le décide, pour chercher les baisses de prix, les produits rappelés et les nouvelles versions. Il ne le fait plus si vous la fermez en la balayant vers le haut, ni en mode économie d'énergie.")
            }

            Section {
                step(1, "Dans Raccourcis, créez une automatisation.")
                step(2, "Choisissez « Heure de la journée », l'heure, chaque jour, sans confirmation.")
                step(3, "Ajoutez l'action « Vérifier les prix » de Lemwincher.")
                Link(destination: Self.shortcuts) {
                    Label("Ouvrir Raccourcis", systemImage: "arrow.up.forward.app")
                }
            } header: {
                Text("Chaque jour à la même heure")
            } footer: {
                Text("Le plus sûr : la vérification se fait à l'heure dite, même si vous avez fermé l'app.")
            }

            Section {
                Button {
                    tryOut()
                } label: {
                    Label("Envoyer une notification d'essai", systemImage: "bell")
                }
                .disabled(trying || permission != .authorized)
            } footer: {
                Text(trying ? "Elle arrive dans dix secondes : verrouillez l'iPhone."
                            : "Elle arrive dix secondes après, le temps de verrouiller l'iPhone.")
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            canWakeUp = UIApplication.shared.backgroundRefreshStatus != .denied
            permission = await Notifier.permission()
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(.body.monospacedDigit().weight(.semibold))
                .foregroundStyle(Color.brand)
                .accessibilityLabel("Étape \(number)")
            Text(text.unbroken)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// iOS ne pose la question qu'une fois ; ensuite, c'est dans ses réglages.
    private func allow(asked: Bool) {
        if asked { return open(UIApplication.openNotificationSettingsURLString) }
        Task {
            await Notifier.requestPermission()
            permission = await Notifier.permission()
        }
    }

    private func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        UIApplication.shared.open(url)
    }

    private func tryOut() {
        trying = true
        Notifier.schedule(id: "essai", title: "Lemwincher", body: "Les notifications arrivent bien, même app fermée.",
                          at: Date().addingTimeInterval(10))
        Task {
            try? await Task.sleep(for: .seconds(12))
            trying = false
        }
    }
}
