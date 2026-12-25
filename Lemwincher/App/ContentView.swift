import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var bindable = model
        // Barre d'onglets en verre (iOS 26), qui se rétracte quand on fait défiler une liste.
        TabView(selection: $bindable.selectedTab) {
            Tab("Autour de moi", systemImage: "map", value: AppTab.stores) {
                StoresView()
            }
            Tab("Produits", systemImage: "basket", value: AppTab.compare) {
                SearchView()
            }
            Tab("Recettes", systemImage: "fork.knife", value: AppTab.recipes) {
                RecipesView()
            }
            Tab("Ma liste", systemImage: "cart", value: AppTab.list) {
                ShoppingListView()
            }
            .badge(model.state.shoppingList.filter { !$0.checked }.count)
            Tab("Budget", systemImage: "eurosign.circle", value: AppTab.budget) {
                BudgetView()
            }
        }
        // Pas pendant les tests d'interface : la barre rétractée ne montre plus que l'onglet en cours.
        .tabBarMinimizeBehavior(model.isUITest ? .never : .onScrollDown)
        // Apparence choisie dans les Réglages (sinon celle de l'iPhone).
        .preferredColorScheme(model.settings.appearance.colorScheme)
        .sheet(isPresented: $bindable.showSettings) {
            SettingsView()
        }
        // Une dépense ajoutée depuis n'importe quel écran peut franchir 80 % ou 100 % du budget.
        .alert("Budget courses", isPresented: Binding(
            get: { model.budgetAlert != nil },
            set: { if !$0 { model.budgetAlert = nil } }
        ), presenting: model.budgetAlert) { _ in
            Button("OK") {}
        } message: { message in
            Text(message)
        }
        .fullScreenCover(isPresented: Binding(
            get: { !model.state.settings.hasSeenOnboarding },
            set: { shown in
                if !shown { model.state.settings.hasSeenOnboarding = true }
            }
        )) {
            OnboardingView()
        }
        // À chaque retour dans l'app.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            model.reloadIfNeeded()
            CookingTimers.shared.restore()
            CookingTimers.shared.cleanUp()
            if !model.isUITest {
                if model.settings.hasSeenOnboarding { model.locationManager.request() }
                Signature.planReminders()
                AwayCheck.plan()
            }
            await UpdateWatch.shared.look()
            // L'accueil la montre : pas besoin d'une notification en plus.
            UpdateWatch.shared.markSeen()
            // Rayons suivis (relus au plus toutes les 12 h), après les magasins et les prix de l'écran.
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            await model.refreshTrackedPages()
        }
    }
}
