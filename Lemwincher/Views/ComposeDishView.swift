import SwiftUI

/// Le plat en cours de composition : ce qui est choisi dans chaque famille.
struct DishDraft: Equatable {
    var base: DishPart? = DishComposer.bases.first
    var protein: DishPart? = DishComposer.proteins.first
    var vegetables: [DishPart] = Array(DishComposer.vegetables.prefix(2))
    var flavor: DishPart? = DishComposer.flavors.first

    static let maxVegetables = 4

    /// Choisit un élément ; le toucher une deuxième fois le retire.
    mutating func toggle(_ part: DishPart) {
        switch part.kind {
        case .base: base = base == part ? nil : part
        case .protein: protein = protein == part ? nil : part
        case .flavor: flavor = flavor == part ? nil : part
        case .vegetable:
            if let index = vegetables.firstIndex(of: part) {
                vegetables.remove(at: index)
            } else if vegetables.count < Self.maxVegetables {
                vegetables.append(part)
            }
        }
    }

    func contains(_ part: DishPart) -> Bool {
        base == part || protein == part || flavor == part || vegetables.contains(part)
    }

    /// La recette qui en sort ; la viande et le poisson sont laissés de côté si on mange végétarien.
    func recipe(vegetarian: Bool) -> Recipe? {
        let usable = vegetarian && protein?.isVegetarian == false ? nil : protein
        return DishComposer.compose(base: base, protein: usable, vegetables: vegetables, flavor: flavor, servings: 1)
    }
}

/// « Composer » : on choisit un féculent, une protéine, des légumes et une saveur ; l'app en fait une recette
/// complète. Le plat reste visible en bas de l'écran pendant qu'on choisit.
struct ComposeDishView: View {
    @Environment(AppModel.self) private var model
    @Binding var draft: DishDraft
    @State private var rolls = 0

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        let vegetarian = model.settings.vegetarian

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Button {
                    withAnimation(.snappy) { surprise(vegetarian: vegetarian) }
                } label: {
                    WideLabel(title: "Surprenez-moi", systemImage: "dice")
                }
                .secondaryButton()
                .sensoryFeedback(.impact, trigger: rolls)
                .accessibilityIdentifier("surpriseDish")

                ForEach(DishPart.Kind.allCases, id: \.self) { kind in
                    partGrid(kind, parts: DishComposer.parts(kind, vegetarian: vegetarian))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .background(Look.ground)
        .safeAreaBar(edge: .bottom) {
            if let recipe = draft.recipe(vegetarian: vegetarian) { resultBar(recipe) }
        }
        .sensoryFeedback(.selection, trigger: draft)
    }

    /// Le plat obtenu : toucher ouvre sa recette (quantités, étapes, prix).
    private func resultBar(_ recipe: Recipe) -> some View {
        NavigationLink(value: recipe) {
            HStack(spacing: 12) {
                Text(recipe.emoji)
                    .font(.system(size: 34))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipe.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("Voir la recette · \(RecipeFormat.duration(recipe.minutes))")
                        .font(.footnote)
                        .foregroundStyle(Color.brand)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .contentShape(.rect(cornerRadius: Look.corner))
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Look.corner))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("composedDish")
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func partGrid(_ kind: DishPart.Kind, parts: [DishPart]) -> some View {
        let full = kind == .vegetable && draft.vegetables.count >= DishDraft.maxVegetables
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(kind.title)
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                if kind == .vegetable {
                    Text("jusqu'à \(DishDraft.maxVegetables)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(parts) { part in
                    let selected = draft.contains(part)
                    Button {
                        withAnimation(.snappy) { draft.toggle(part) }
                    } label: {
                        DishPartTile(part: part, selected: selected)
                    }
                    .buttonStyle(PressStyle())
                    .disabled(full && !selected)
                    .accessibilityLabel(part.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private func surprise(vegetarian: Bool) {
        var rng = SystemRandomNumberGenerator()
        let idea = DishComposer.surprise(vegetarian: vegetarian, using: &rng)
        draft = DishDraft(base: idea.base, protein: idea.protein, vegetables: idea.vegetables, flavor: idea.flavor)
        rolls += 1
    }
}

private struct DishPartTile: View {
    let part: DishPart
    let selected: Bool

    var body: some View {
        VStack(spacing: 6) {
            Text(part.emoji)
                .font(.system(size: 32))
            Text(part.name)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 88)
        .background(Look.surface, in: .rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(selected ? Color.brand : Color.clear, lineWidth: 2)
        }
        .overlay(alignment: .topTrailing) {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.brand)
                    .padding(7)
            }
        }
    }
}

// MARK: - Menu de la semaine

/// « Menu » : un plat par jour à partir d'aujourd'hui, une autre idée pour un jour, et les courses en un geste.
struct WeekMenuView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("menuRepas") private var count = 5
    @AppStorage("menuEconomique") private var cheapFirst = true
    @State private var message: String?

    var body: some View {
        let days = model.menuDays
        let upcoming = days.filter { !$0.isPast() }.map(\.recipe)
        let missing = RecipeEngine.shoppingNames(for: upcoming, listNames: model.listNames)

        List {
            if days.isEmpty {
                ContentUnavailableView {
                    Label("Pas encore de menu", systemImage: "calendar")
                } description: {
                    Text("L'app choisit des plats variés et prépare la liste de courses.")
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(days) { day in dayRow(day) }
                } header: {
                    Text("Votre semaine")
                }
                if !upcoming.isEmpty { shoppingSection(missing) }
            }
            settingsSection(isFirst: days.isEmpty)
        }
        .sensoryFeedback(.success, trigger: message)
    }

    private func dayRow(_ day: MenuDay) -> some View {
        let past = day.isPast()
        return NavigationLink(value: day.recipe) {
            HStack(spacing: 12) {
                RecipeEmojiBadge(emoji: day.recipe.emoji, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.label())
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(past ? Color.secondary : Color.brand)
                    Text(day.recipe.name)
                        .font(.body)
                        .foregroundStyle(past ? Color.secondary : Color.primary)
                        .lineLimit(2)
                    Text(RecipeFormat.duration(day.recipe.minutes))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if !past {
                    IconButton(title: "Une autre idée", systemImage: "arrow.triangle.2.circlepath") { replace(day.recipe) }
                }
            }
        }
    }

    @ViewBuilder
    private func shoppingSection(_ missing: [String]) -> some View {
        Section {
            Button {
                let added = model.addIngredients(missing)
                message = added == 1 ? "1 article ajouté" : "\(added) articles ajoutés"
            } label: {
                WideLabel(title: missing.isEmpty ? "Tout est dans votre liste"
                              : missing.count == 1 ? "Ajouter l'article à ma liste"
                              : "Ajouter les \(missing.count) articles à ma liste",
                          systemImage: missing.isEmpty ? "checkmark" : "cart.badge.plus")
            }
            .primaryButton()
            .disabled(missing.isEmpty)
            .accessibilityIdentifier("addWeekShopping")
            .clearListRow(top: 0, bottom: 0)
        }
        .listSectionSpacing(14)
        if let message {
            Section { AddedToListRow(text: message) }
        }
    }

    private func settingsSection(isFirst: Bool) -> some View {
        Section {
            Stepper(value: $count, in: 2...7) {
                Label("\(count) repas", systemImage: "fork.knife")
            }
            Toggle(isOn: $cheapFirst) {
                Label("Économiques d'abord", systemImage: "eurosign.circle")
            }
            .tint(Color.brandFill)
            Button(action: generate) {
                Label(isFirst ? "Proposer un menu" : "Proposer un autre menu", systemImage: "calendar.badge.plus")
            }
            .accessibilityIdentifier("generateMenu")
        } header: {
            if !isFirst { Text("Changer de menu") }
        }
    }

    private func generate() {
        var rng = SystemRandomNumberGenerator()
        let menu = RecipeEngine.weekMenu(from: model.recipes, count: count, cheapFirst: cheapFirst, using: &rng)
        withAnimation(.snappy) {
            model.setWeekMenu(menu)
            message = nil
        }
    }

    private func replace(_ recipe: Recipe) {
        var rng = SystemRandomNumberGenerator()
        guard let other = RecipeEngine.replacement(for: recipe, in: model.weekMenu, from: model.recipes, using: &rng),
              let index = model.state.weekMenu.firstIndex(of: recipe.id) else { return }
        withAnimation(.snappy) {
            model.state.weekMenu[index] = other.id
            message = nil
        }
    }
}

/// « 5 articles ajoutés », et le chemin vers la liste.
struct AddedToListRow: View {
    @Environment(AppModel.self) private var model
    let text: String

    var body: some View {
        HStack {
            InlineLabel(text, systemImage: "checkmark", spacing: 8)
                .foregroundStyle(Color.brand)
            Spacer(minLength: 8)
            Button("Voir ma liste") { model.selectedTab = .list }
                .buttonStyle(.borderless)
                .fontWeight(.medium)
        }
        .font(.subheadline)
    }
}
