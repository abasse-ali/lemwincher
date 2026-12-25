import SwiftUI

/// Onglet « Recettes » : des idées selon votre liste, un plat à composer, le menu de la semaine.
struct RecipesView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case ideas = "Idées"
        case compose = "Composer"
        case week = "Menu"

        var id: String { rawValue }
    }

    @State private var mode: Mode = .ideas
    @State private var path = NavigationPath()
    /// Le plat en cours de composition reste là quand on passe d'un affichage à l'autre.
    @State private var dish = DishDraft()
    /// Transitions « zoom » : la carte d'une recette s'agrandit jusqu'à la recette.
    @Namespace private var zoom
    /// Écrire une nouvelle recette (« + » ou carte « Créez vos recettes »).
    @State private var editing: MyRecipeEditorRequest?
    /// Recette enregistrée, ouverte une fois la feuille de l'éditeur fermée.
    @State private var savedRecipe: Recipe?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch mode {
                case .ideas: RecipeIdeasView(onCreate: newRecipe)
                case .compose: ComposeDishView(draft: $dish)
                case .week: WeekMenuView()
                }
            }
            // Sous la barre de titre ; le contenu défile dessous.
            .safeAreaBar(edge: .top) {
                Picker("Affichage", selection: $mode) {
                    ForEach(Mode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .accessibilityIdentifier("recipesMode")
            }
            .navigationTitle("Recettes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsButton() }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Nouvelle recette", systemImage: "plus", action: newRecipe)
                        .accessibilityIdentifier("newMyRecipe")
                    DietMenu()
                }
            }
            .appDestinations()
            .navigationDestination(for: ZoomedRecipe.self) { entry in
                RecipeDetailView(recipe: entry.recipe)
                    .zoomDestination(entry.source, in: zoom)
            }
            // La recette enregistrée s'ouvre une fois la feuille fermée (pendant la fermeture,
            // iOS 26 ignore l'ouverture d'un écran).
            .sheet(item: $editing, onDismiss: {
                if let recipe = savedRecipe {
                    savedRecipe = nil
                    path.append(recipe)
                }
            }) { request in
                MyRecipeEditor(recipe: request.recipe, isNew: request.isNew) { saved in
                    savedRecipe = saved.recipe
                }
            }
        }
        .environment(\.zoomNamespace, zoom)
        .environment(\.openRecipe) { recipe in path.append(recipe) }
    }

    private func newRecipe() {
        editing = MyRecipeEditorRequest(recipe: MyRecipe(), isNew: true)
    }
}

/// Recette ouverte depuis sa carte (transition zoom) ; ailleurs, `Recipe` s'ouvre normalement.
/// `source` : la carte d'où elle part (une recette peut être à la fois dans le bandeau et dans la liste).
struct ZoomedRecipe: Hashable {
    let recipe: Recipe
    let source: String
}

// MARK: - Idées

struct RecipeIdeasView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.zoomNamespace) private var zoom
    /// Écrire une nouvelle recette.
    var onCreate: () -> Void = {}
    @State private var query = ""
    @State private var filter: IdeaFilter = .all

    enum IdeaFilter: Hashable, Identifiable {
        case all, mine, course(RecipeCourse), quick, cheap, vegetarian, favorites

        var id: String { label }

        var label: String {
            switch self {
            case .all: return "Tout"
            case .mine: return "Mes recettes"
            case .course(let course): return course.label
            case .quick: return "≤ 20 min"
            case .cheap: return "Économique"
            case .vegetarian: return "Végétarien"
            case .favorites: return "Favoris"
            }
        }

        static let choices: [IdeaFilter] = [.all, .favorites, .mine, .course(.main), .quick, .cheap, .vegetarian,
                                            .course(.starter), .course(.dessert), .course(.breakfast)]
    }

    var body: some View {
        let recipes = model.recipes
        let listNames = model.listNames
        let shown = filtered(RecipeEngine.search(recipes, query: query))

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if query.trimmed.isEmpty {
                    suggestions(recipes, listNames: listNames)
                }
                filterChips
                Text(shown.count == 1 ? "1 recette" : "\(shown.count) recettes")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ForEach(shown) { recipe in
                    NavigationLink(value: ZoomedRecipe(recipe: recipe, source: "carte-\(recipe.id)")) {
                        RecipeCard(recipe: recipe,
                                   have: RecipeEngine.matchCount(recipe, listNames: listNames),
                                   favorite: model.isFavorite(recipe: recipe.id))
                    }
                    .buttonStyle(PressStyle())
                    .zoomSource("carte-\(recipe.id)", in: zoom)
                    .accessibilityIdentifier("recipeCard")
                }
                if shown.isEmpty { emptyState }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Look.ground)
        .scrollDismissesKeyboard(.immediately)
        .searchable(text: $query, prompt: "Un plat ou un ingrédient")
    }

    /// Mes recettes, puis celles qui vont avec la liste (sinon des idées du jour).
    @ViewBuilder
    private func suggestions(_ recipes: [Recipe], listNames: [String]) -> some View {
        let mine = recipes.filter(\.isMine)
        let fromList = Array(RecipeEngine.suggested(recipes, listNames: listNames).prefix(8))
        DietBanner()
        if mine.isEmpty {
            CreateRecipeCard(action: onCreate)
                .padding(.bottom, 12)
        } else {
            RecipeCarousel(title: "Mes recettes", recipes: Array(mine.prefix(12)), listNames: listNames, onAdd: onCreate)
                .padding(.bottom, 12)
        }
        if fromList.isEmpty {
            RecipeCarousel(title: "Idées du jour", recipes: dailyPicks(recipes), listNames: listNames)
                .padding(.bottom, 12)
        } else {
            RecipeCarousel(title: "Avec votre liste", recipes: fromList, listNames: listNames)
                .padding(.bottom, 12)
        }
        Text("Toutes les recettes")
            .font(.title3.bold())
            .accessibilityAddTraits(.isHeader)
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(IdeaFilter.choices) { item in
                    Chip(title: item.label, selected: filter == item) {
                        withAnimation(.snappy) { filter = item }
                    }
                }
            }
        }
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: filter)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(filter == .favorites ? "Aucun favori" : "Aucune recette", systemImage: "fork.knife")
        } description: {
            switch filter {
            case .favorites: Text("Touchez l'étoile en haut d'une recette pour la retrouver ici.")
            case .mine: Text("Écrivez votre première recette avec le bouton +.")
            default: Text("Essayez un autre mot, ou composez votre plat.")
            }
        }
        .padding(.top, 20)
    }

    private func filtered(_ recipes: [Recipe]) -> [Recipe] {
        switch filter {
        case .all: return recipes
        case .mine: return recipes.filter(\.isMine)
        case .course(let course): return recipes.filter { $0.course == course }
        case .quick: return recipes.filter(\.isQuick)
        case .cheap: return recipes.filter { $0.tags.contains(.cheap) }
        case .vegetarian: return recipes.filter(\.isVegetarian)
        case .favorites: return recipes.filter { model.isFavorite(recipe: $0.id) }
        }
    }

    /// Six plats qui changent chaque jour.
    private func dailyPicks(_ recipes: [Recipe]) -> [Recipe] {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        var rng = SeededGenerator(seed: UInt64(day))
        return Array(recipes.filter { $0.course == .main }.shuffled(using: &rng).prefix(6))
    }
}

// MARK: - Composants

/// L'image d'une recette (un emoji) sur un carré gris arrondi.
struct RecipeEmojiBadge: View {
    let emoji: String
    var size: CGFloat = 64

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26)
            .fill(Look.fill)
            .frame(width: size, height: size)
            .overlay { Text(emoji).font(.system(size: size * 0.56)) }
            .accessibilityHidden(true)
    }
}

/// Recette dans la liste : image, nom, phrase d'accroche, durée, et ce que vous avez déjà.
struct RecipeCard: View {
    let recipe: Recipe
    var have: Int = 0
    var favorite = false

    private var facts: String {
        Fmt.join(recipe.isMine ? "Ma recette" : nil,
                 RecipeFormat.duration(recipe.minutes),
                 recipe.isVegetarian ? "Végétarien" : nil,
                 recipe.tags.contains(.cheap) ? "Économique" : nil)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RecipeEmojiBadge(emoji: recipe.emoji, size: 68)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(recipe.name)
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if favorite { FavoriteMark() }
                }
                Text(recipe.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text(facts)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, 2)
                if have > 0 {
                    InlineLabel("\(have) sur \(recipe.shoppingIngredients.count) dans votre liste", systemImage: "cart")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.brand)
                }
            }
            .multilineTextAlignment(.leading)
        }
        .card(padding: 14)
    }
}

/// Carte « Créez vos recettes » (tant que « Mes recettes » est vide).
struct CreateRecipeCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                IconTile(systemImage: "square.and.pencil", size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Créez vos recettes")
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                    Text("Écrivez-les, ou collez-en une copiée d'un site.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.brand)
                    .accessibilityHidden(true)
            }
            .card(padding: 14)
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("createMyRecipeCard")
    }
}

/// Recettes côte à côte, qu'on fait défiler.
struct RecipeCarousel: View {
    @Environment(\.zoomNamespace) private var zoom
    let title: String
    let recipes: [Recipe]
    let listNames: [String]
    /// Bouton « Nouvelle » à côté du titre (Mes recettes).
    var onAdd: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let onAdd {
                    Button("Nouvelle", action: onAdd)
                        .font(.subheadline.weight(.medium))
                        .accessibilityIdentifier("addMyRecipe")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(recipes) { recipe in
                        NavigationLink(value: ZoomedRecipe(recipe: recipe, source: "tuile-\(recipe.id)")) {
                            RecipeTile(recipe: recipe, have: RecipeEngine.matchCount(recipe, listNames: listNames))
                        }
                        .buttonStyle(PressStyle())
                        .zoomSource("tuile-\(recipe.id)", in: zoom)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }
}

/// Une recette en carte haute : image, nom, durée et ce que vous avez déjà.
struct RecipeTile: View {
    let recipe: Recipe
    var have: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(recipe.emoji)
                .font(.system(size: 52))
                .accessibilityHidden(true)
            Spacer(minLength: 6)
            Text(recipe.name)
                .font(.headline)
                .foregroundStyle(Color.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            HStack(spacing: 4) {
                Text(RecipeFormat.duration(recipe.minutes))
                    .foregroundStyle(.secondary)
                if have > 0 {
                    Text("·").foregroundStyle(.secondary)
                    InlineLabel("\(have) sur \(recipe.shoppingIngredients.count)", systemImage: "cart", spacing: 3)
                        .foregroundStyle(Color.brand)
                }
            }
            .font(.footnote)
            .lineLimit(1)
        }
        .padding(16)
        .frame(width: 176, height: 176, alignment: .topLeading)
        .background(Look.surface, in: .rect(cornerRadius: Look.corner))
    }
}

/// « Sans porc », « Végétarien » : ce qui est filtré.
struct DietBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let diet = Fmt.join(model.settings.noPork ? "Sans porc" : nil, model.settings.vegetarian ? "Végétarien" : nil)
        if !diet.isEmpty {
            InlineLabel("\(diet) : recettes et produits filtrés", systemImage: "checkmark")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// Menu « Mon alimentation » (en haut à droite de l'onglet Recettes).
struct DietMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var bindable = model
        Menu("Mon alimentation", systemImage: "slider.horizontal.3") {
            Section("Mon alimentation") {
                Toggle("Sans porc", isOn: $bindable.state.settings.noPork)
                Toggle("Végétarien", isOn: $bindable.state.settings.vegetarian)
            }
            Section("Je cuisine d'habitude pour") {
                Picker("Personnes", selection: $bindable.state.settings.defaultServings) {
                    ForEach(ServingsPicker.choices, id: \.self) { count in
                        Text(count == 1 ? "1 personne" : "\(count) personnes").tag(count)
                    }
                }
            }
        }
    }
}

/// Roue dentée qui ouvre les réglages.
struct SettingsButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Réglages", systemImage: "gearshape") { model.showSettings = true }
            .accessibilityIdentifier("settingsButton")
    }
}

/// Choix du nombre de personnes (1 le plus souvent, parfois 2 ou 4).
struct ServingsPicker: View {
    static let choices = [1, 2, 4, 6]
    @Binding var people: Int

    var body: some View {
        HStack(spacing: 16) {
            Label("Personnes", systemImage: "person.2")
            Spacer(minLength: 0)
            Picker("Personnes", selection: $people.animation(.snappy)) {
                ForEach(Self.choices, id: \.self) { count in
                    Text("\(count)")
                        .accessibilityLabel(count == 1 ? "1 personne" : "\(count) personnes")
                        .tag(count)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 190)
        }
    }
}
