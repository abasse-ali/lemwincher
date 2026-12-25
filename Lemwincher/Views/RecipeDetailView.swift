import SwiftUI

/// Une recette : quantités pour 1, 2, 4 ou 6 personnes, ingrédients reliés à « Ma liste », étapes,
/// mode cuisine pas à pas et vrais prix des courses.
struct RecipeDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openRecipe) private var openRecipe
    /// Recette ouverte ; une des miennes est relue à chaque affichage (elle a pu être modifiée).
    private let opened: Recipe
    private var recipe: Recipe { model.recipe(id: opened.id) ?? opened }

    init(recipe: Recipe) {
        opened = recipe
    }

    /// 0 : pas encore choisi (on prend le réglage « je cuisine d'habitude pour »).
    @State private var chosenPeople = 0
    @State private var cooking = false
    @State private var addedMessage: String?
    @State private var prices: [String: ProductSuggestion] = [:]
    /// Ingrédients cherchés sans qu'aucun prix soit connu.
    @State private var withoutPrice: Set<String> = []
    @State private var pricing = false
    /// Open Prices n'a pas répondu pour au moins un ingrédient.
    @State private var pricesFailed = false
    /// Écrire, modifier ou personnaliser (éditeur de Mes recettes).
    @State private var editing: MyRecipeEditorRequest?
    @State private var confirmDelete = false
    /// Copie enregistrée depuis un autre onglet : où la retrouver.
    @State private var savedMessage: String?
    /// Copie enregistrée, ouverte une fois la feuille de l'éditeur fermée.
    @State private var savedCopy: Recipe?

    private var people: Int { chosenPeople == 0 ? model.settings.defaultServings : chosenPeople }
    private var isComposed: Bool { recipe.id.hasPrefix("compose:") }

    var body: some View {
        List {
            Section {
                header
                    .clearListRow(top: 0, bottom: 8)
                Button {
                    cooking = true
                } label: {
                    WideLabel(title: "Cuisiner pas à pas", systemImage: "play.fill")
                }
                .primaryButton()
                .accessibilityIdentifier("startCooking")
                .clearListRow(top: 0, bottom: 0)
            }
            ingredientsSection
            stepsSection
            pricesSection
        }
        .startsAtTop()
        .navigationTitle(recipe.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !isComposed {
                    let favorite = model.isFavorite(recipe: recipe.id)
                    Button(favorite ? "Retirer des favoris" : "Ajouter aux favoris",
                           systemImage: favorite ? "star.fill" : "star") {
                        model.toggleFavorite(recipe: recipe.id)
                    }
                }
                recipeMenu
            }
        }
        .fullScreenCover(isPresented: $cooking) {
            CookingModeView(recipe: recipe, people: people)
        }
        .sheet(item: $editing, onDismiss: openSavedCopy) { request in
            MyRecipeEditor(recipe: request.recipe, isNew: request.isNew) { saved in
                if request.isNew { savedCopy = saved.recipe }
            }
        }
        .confirmationDialog("Supprimer « \(recipe.name) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer la recette", role: .destructive) {
                if let mine = model.myRecipe(for: recipe.id) {
                    model.deleteMyRecipe(mine.id)
                    dismiss()
                }
            }
        } message: {
            Text("Elle disparaît aussi de vos favoris et du menu de la semaine.")
        }
        .alert("Recette enregistrée", isPresented: Binding(get: { savedMessage != nil },
                                                          set: { if !$0 { savedMessage = nil } })) {
            Button("OK") { savedMessage = nil }
        } message: {
            Text(savedMessage ?? "")
        }
        .sensoryFeedback(.success, trigger: addedMessage)
    }

    /// Nouvelle recette (copie personnalisée) : on l'ouvre dans Recettes, sinon on dit où la trouver.
    private func openSavedCopy() {
        guard let copy = savedCopy else { return }
        savedCopy = nil
        if let openRecipe {
            openRecipe(copy)
        } else {
            savedMessage = "« \(copy.name) » est dans Mes recettes, onglet Recettes."
        }
    }

    /// « … » : partager ; modifier, dupliquer ou supprimer une de mes recettes ; personnaliser une recette de l'app.
    private var recipeMenu: some View {
        Menu("Plus", systemImage: "ellipsis") {
            ShareLink("Partager", item: recipe.shareText(people: people))
            if let mine = model.myRecipe(for: recipe.id) {
                Button("Modifier", systemImage: "pencil") {
                    editing = MyRecipeEditorRequest(recipe: mine, isNew: false)
                }
                Button("Dupliquer", systemImage: "plus.square.on.square") {
                    var copy = MyRecipe(copying: recipe)
                    copy.name = "\(recipe.name) (copie)"
                    editing = MyRecipeEditorRequest(recipe: copy, isNew: true)
                }
                Section {
                    Button("Supprimer…", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            } else {
                Button(isComposed ? "Enregistrer dans mes recettes" : "Personnaliser", systemImage: "square.and.pencil") {
                    editing = MyRecipeEditorRequest(recipe: MyRecipe(copying: recipe), isNew: true)
                }
            }
        }
        .accessibilityIdentifier("recipeMenu")
    }

    // MARK: En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                RecipeEmojiBadge(emoji: recipe.emoji, size: 92)
                VStack(alignment: .leading, spacing: 4) {
                    Text(recipe.name)
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    Text(Fmt.join(recipe.course.singular, recipe.isMine ? "Ma recette" : nil,
                                  RecipeFormat.duration(recipe.minutes)))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if !recipe.summary.isEmpty {
                Text(recipe.summary)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let diet = dietText {
                InlineLabel(diet, systemImage: "checkmark")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var dietText: String? {
        if recipe.isVegetarian { return "Végétarien" }
        return model.settings.noPork && !recipe.containsPork ? "Sans porc" : nil
    }

    // MARK: Ingrédients

    private var ingredientsSection: some View {
        let scale = recipe.scale(for: people)
        let listNames = model.listNames
        let missing = RecipeEngine.missing(recipe, listNames: listNames)
        return Section("Ingrédients") {
            ServingsPicker(people: Binding(get: { people }, set: { chosenPeople = $0 }))
            ForEach(recipe.ingredients) { ingredient in
                IngredientRow(ingredient: ingredient, amount: ingredient.amount(scale: scale),
                              inList: RecipeEngine.isInList(ingredient.shopping, listNames: listNames)) {
                    if model.addIngredients([ingredient.shopping]) > 0 {
                        addedMessage = "« \(ingredient.shopping) » ajouté"
                    }
                }
            }
            if !missing.isEmpty {
                Button {
                    let added = model.addIngredients(missing.map(\.shopping))
                    addedMessage = added == 1 ? "1 article ajouté" : "\(added) articles ajoutés"
                } label: {
                    Label(missing.count == 1 ? "Ajouter l'ingrédient manquant à ma liste"
                              : "Ajouter les \(missing.count) ingrédients à ma liste",
                          systemImage: "cart.badge.plus")
                }
                .accessibilityIdentifier("addMissingIngredients")
            }
            if let addedMessage { AddedToListRow(text: addedMessage) }
        }
    }

    // MARK: Étapes

    private var stepsSection: some View {
        Section("Préparation") {
            ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    RankDisc(rank: index + 1)
                    Text(step)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: Prix réels

    @ViewBuilder
    private var pricesSection: some View {
        let shopping = uniqueShopping
        let found = shopping.compactMap { prices[$0]?.offer }
        let started = pricing || !prices.isEmpty || !withoutPrice.isEmpty || pricesFailed
        if !shopping.isEmpty {
            Section {
                if started {
                    ForEach(shopping, id: \.self) { name in priceRow(name) }
                } else {
                    Button {
                        Task { await findPrices() }
                    } label: {
                        Label("Voir les prix près de chez moi", systemImage: "eurosign.circle")
                    }
                }
                if pricesFailed && !pricing {
                    HStack {
                        TroubleLabel(text: "Open Prices ne répond pas.")
                        Spacer(minLength: 8)
                        Button("Réessayer") { Task { await findPrices() } }
                            .buttonStyle(.borderless)
                            .font(.subheadline.weight(.medium))
                    }
                }
                if !found.isEmpty && !pricing {
                    LabeledContent("Total") {
                        Text(Fmt.price(found.map(\.price).reduce(0, +), model.settings.currency))
                            .monospacedDigit()
                    }
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                }
            } header: {
                Text("Prix des courses")
            } footer: {
                if !found.isEmpty && !pricing {
                    Text("Un paquet de chaque, sans ce qui est déjà dans vos placards.")
                }
            }
        }
    }

    @ViewBuilder
    private func priceRow(_ name: String) -> some View {
        if let suggestion = prices[name], let offer = suggestion.offer {
            NavigationLink(value: suggestion.product) {
                HStack(spacing: 12) {
                    ProductThumb(url: suggestion.product.imageURL, size: 44, name: suggestion.product.name)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(suggestion.product.name).lineLimit(2)
                        Text(offer.place)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    Text(Fmt.price(offer.price, offer.currency))
                        .font(.headline.monospacedDigit())
                        .fixedSize()
                }
            }
        } else {
            HStack {
                Text(name)
                Spacer(minLength: 8)
                if withoutPrice.contains(name) {
                    Text("Prix inconnu").font(.footnote)
                } else if pricing {
                    ProgressView()
                }
            }
            .foregroundStyle(.secondary)
        }
    }

    private var uniqueShopping: [String] {
        var names: [String] = []
        for ingredient in recipe.shoppingIngredients where !names.contains(ingredient.shopping) {
            names.append(ingredient.shopping)
        }
        return names
    }

    /// Pour chaque ingrédient, le produit le moins cher dont le prix est connu ; trois recherches à la fois.
    @MainActor
    private func findPrices() async {
        guard !pricing else { return }
        pricing = true
        pricesFailed = false
        withoutPrice.removeAll()
        defer { pricing = false }
        let names = uniqueShopping.filter { prices[$0] == nil }
        await withTaskGroup(of: Void.self) { group in
            for (index, name) in names.enumerated() {
                if index >= 3 { _ = await group.next() }
                group.addTask { await findPrice(name) }
            }
        }
    }

    @MainActor
    private func findPrice(_ name: String) async {
        await model.loadSuggestions(for: name, pricesOnly: true)
        let results = model.suggestionResults(for: name)
        let items = SuggestionEngine.merge(personal: model.personalSuggestions(for: name), remote: results.items)
        if let best = items.first(where: { $0.offer != nil && model.dietAllows($0.product) }) {
            prices[name] = best
        } else if results.pricesUnavailable {
            pricesFailed = true
        } else {
            withoutPrice.insert(name)
        }
    }
}

/// Un ingrédient, sa quantité, et s'il est déjà dans la liste (sinon, le bouton pour l'y mettre).
private struct IngredientRow: View {
    let ingredient: RecipeIngredient
    let amount: String
    let inList: Bool
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(ingredient.name)
                if ingredient.pantry {
                    Text("Placard").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(amount)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if !ingredient.pantry {
                if inList {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.brand)
                        .frame(width: IconButton.width)
                        .accessibilityLabel("Déjà dans ma liste")
                } else {
                    IconButton(title: "Ajouter \(ingredient.shopping) à ma liste", systemImage: "plus", action: onAdd)
                }
            }
        }
    }
}
