import BackgroundTasks
import Foundation
import UIKit

/// Un travail commencé dans l'app et qu'on la quitte : iOS laisse encore une trentaine de secondes pour le finir.
@MainActor
final class ExtraTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// App fermée : cherche les baisses de prix, les rappels de produits et la nouvelle version, et prévient.
/// iOS choisit les moments : un court réveil dans la journée, un plus long quand l'iPhone ne sert pas. À heure fixe,
/// c'est l'action « Vérifier les prix » d'une automatisation de Raccourcis qui s'en charge (App/AppIntents.swift).
enum AwayCheck {
    /// Doivent correspondre à BGTaskSchedulerPermittedIdentifiers (Config/Lemwincher-Info.plist).
    static let shortTask = "com.lemwincher.app.refresh"
    static let longTask = "com.lemwincher.app.rayons"

    private static let dateKey = "derniereVerificationFermee"
    private static let recallsKey = "rappelsAnnonces"

    /// La dernière vérification faite app fermée (Réglages › Notifications).
    static var last: Date? { UserDefaults.standard.object(forKey: dateKey) as? Date }

    // MARK: Les réveils d'iOS

    /// Le réveil long. À appeler avant la fin du lancement de l'app ; le court est dans LemwincherApp.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: longTask, using: .main) { task in
            plan()
            // iOS donne quelques minutes, et prévient avant de les reprendre.
            let work = Task { @MainActor in
                await run(seconds: 300)
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    /// Demande les prochains réveils à iOS. Une nouvelle demande remplace la précédente.
    static func plan() {
        Task.detached(priority: .utility) {
            let short = BGAppRefreshTaskRequest(identifier: shortTask)
            short.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 3600)
            let long = BGProcessingTaskRequest(identifier: longTask)
            long.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
            long.requiresNetworkConnectivity = true
            do {
                try BGTaskScheduler.shared.submit(short)
                try BGTaskScheduler.shared.submit(long)
            } catch {
                // Actualisation en arrière-plan coupée dans les réglages de l'iPhone, ou simulateur.
                Log.info(.app, "iOS ne réveillera pas l'app", details: error.localizedDescription)
            }
        }
    }

    // MARK: La vérification

    /// `seconds` : le temps qu'iOS laisse. `chosenTime` : l'heure est celle d'une automatisation de l'utilisateur.
    /// Renvoie le nombre de baisses de prix trouvées.
    @MainActor
    @discardableResult
    static func run(seconds: TimeInterval, chosenTime: Bool = false) async -> Int {
        Notifier.waitsForMorning = !chosenTime
        defer { Notifier.waitsForMorning = true }
        let model = AppModel.shared
        model.reloadIfNeeded()
        let deadline = Date().addingTimeInterval(seconds)
        let drops = await within(seconds) {
            async let version: Void = announceVersion()
            async let recalls: Void = announceRecalls()
            let watched = await model.checkWatchlist(notify: true)
            _ = await (version, recalls)
            return await watched + model.refreshTrackedPages(until: deadline)
        }
        model.save()
        UserDefaults.standard.set(Date(), forKey: dateKey)
        Log.info(.app, "Vérification app fermée : \(drops) baisse\(drops > 1 ? "s" : "") de prix")
        AppLog.shared.saveNow()
        return drops
    }

    /// Arrête le travail au bout de `seconds`, ou quand iOS reprend la main.
    @MainActor
    static func within(_ seconds: TimeInterval, _ work: @escaping @MainActor () async -> Int) async -> Int {
        let job = Task { await work() }
        let clock = Task {
            try? await Task.sleep(for: .seconds(seconds))
            job.cancel()
        }
        defer { clock.cancel() }
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
    }

    /// Une version plus récente, dite une seule fois (l'accueil la montre ensuite tant qu'elle n'est pas installée).
    @MainActor
    private static func announceVersion() async {
        let watch = UpdateWatch.shared
        await watch.look(every: 3 * 3600)
        guard let release = watch.unseen else { return }
        watch.markSeen()
        Notifier.announce(title: "Nouvelle version prête",
                          body: release.news.isEmpty ? "Ouvrez Lemwincher pour l'installer." : release.news, id: "version")
    }

    /// Un produit de la liste ou suivi est rappelé : dit une seule fois.
    @MainActor
    private static func announceRecalls() async {
        let model = AppModel.shared
        let products = model.state.shoppingList.map(\.pricedProduct) + model.state.watchlist.map(\.product)
        await model.checkRecalls(for: products.map(\.code), again: true)
        var told = UserDefaults.standard.stringArray(forKey: recallsKey) ?? []
        for product in products {
            guard let recall = model.recall(for: product.code), !told.contains(recall.id) else { continue }
            told.append(recall.id)
            let reason = recall.reason.map { " (\($0))" } ?? ""
            Notifier.announce(title: "Produit rappelé",
                              body: "\(product.name)\(reason). Vérifiez le lot sur l'emballage.",
                              id: "rappel-\(recall.id)")
        }
        UserDefaults.standard.set(told, forKey: recallsKey)
    }
}
