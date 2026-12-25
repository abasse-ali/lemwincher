import SwiftUI

@main
struct LemwincherApp: App {
    private let model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Notifier.showWhileOpen()
        Log.info(.app, "Ouverture de Lemwincher \(AppLog.appVersion)",
                 details: "iOS \(AppLog.systemVersion) · \(AppLog.deviceModel)")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .environment(\.locale, Fmt.french)
                .tint(Color.brand)
        }
        .onChange(of: scenePhase) { _, phase in
            // `inactive` aussi : fermée depuis le sélecteur d'apps, elle ne passe pas toujours en arrière-plan.
            guard phase != .active else { return }
            model.save()
            if phase == .background, !model.state.watchlist.isEmpty, !model.isUITest {
                Notifier.scheduleBackgroundRefresh()
            }
        }
        .backgroundTask(.appRefresh(Notifier.refreshTaskID)) {
            await LemwincherApp.refreshWatchlistInBackground()
        }
    }

    /// Lancé par iOS de temps en temps : vérifie les prix suivis et prévient en cas de baisse.
    private static func refreshWatchlistInBackground() async {
        let model = AppModel.shared
        model.reloadIfNeeded()
        await model.checkWatchlist(notify: true)
        model.save()
        if !model.state.watchlist.isEmpty {
            Notifier.scheduleBackgroundRefresh()
        }
    }
}
