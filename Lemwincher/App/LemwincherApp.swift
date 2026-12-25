import SwiftUI

@main
struct LemwincherApp: App {
    private let model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Notifier.listen()
        AwayCheck.register()
        EssaiFond.prepare()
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
            if phase == .background, !model.isUITest { AwayCheck.plan() }
            if phase == .background { EssaiFond.start() }
        }
        // Le réveil court d'iOS : 30 secondes en tout.
        .backgroundTask(.appRefresh(AwayCheck.shortTask)) {
            AwayCheck.plan()
            await AwayCheck.run(seconds: 25)
        }
    }
}
