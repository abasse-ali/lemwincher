import SwiftUI

/// Mode cuisine : une étape par écran, en gros, avec les ingrédients de l'étape, les minuteurs
/// (alerte + Dynamic Island), la lecture à voix haute et l'écran qui reste allumé.
struct CookingModeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let recipe: Recipe
    let people: Int

    /// 0 : mise en place ; 1…n : étapes ; n + 1 : bon appétit.
    @State private var page = 0
    @State private var checked: Set<String> = []
    @StateObject private var reader = StepReader()

    private var lastPage: Int { recipe.steps.count + 1 }
    private var scale: Double { recipe.scale(for: people) }

    var body: some View {
        VStack(spacing: 0) {
            header
            TabView(selection: $page) {
                preparation
                    .tag(0)
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                    stepPage(index: index, step: step)
                        .tag(index + 1)
                }
                finish
                    .tag(lastPage)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            if !CookingTimers.shared.items.isEmpty { CookingTimersBar() }
            controls
        }
        .background(Look.ground)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            reader.stop()
        }
        .onChange(of: page) { _, newPage in
            reader.stop()
            if model.settings.readStepsAloud, newPage >= 1, newPage <= recipe.steps.count {
                reader.read(spoken(newPage - 1))
            }
        }
        .sensoryFeedback(.selection, trigger: page)
    }

    // MARK: En-tête

    private var pageTitle: String {
        if page == 0 { return "Avant de commencer" }
        if page == lastPage { return "Terminé" }
        return "Étape \(page) sur \(recipe.steps.count)"
    }

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button("Fermer le mode cuisine", systemImage: "xmark") { dismiss() }
                    .roundGlass()
                Spacer(minLength: 0)
                VStack(spacing: 2) {
                    Text(recipe.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(pageTitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                Button(reader.speaking ? "Arrêter la lecture" : "Lire l'étape à voix haute",
                       systemImage: reader.speaking ? "speaker.slash" : "speaker.wave.2") {
                    if reader.speaking {
                        reader.stop()
                    } else if page >= 1 && page <= recipe.steps.count {
                        reader.read(spoken(page - 1))
                    }
                }
                .roundGlass()
                .disabled(page == 0 || page == lastPage)
            }
            Track(value: Double(page) / Double(lastPage), height: 4)
                .animation(.snappy, value: page)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: Pages

    private var preparation: some View {
        @Bindable var bindable = model
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Text(recipe.emoji)
                        .font(.system(size: 52))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sortez tout")
                            .font(.title2.bold())
                        Text("Pour \(people) personne\(people > 1 ? "s" : "") · \(RecipeFormat.duration(recipe.minutes))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                VStack(spacing: 0) {
                    ForEach(recipe.ingredients) { ingredient in
                        checkRow(ingredient)
                        if ingredient.id != recipe.ingredients.last?.id { Divider() }
                    }
                }
                .padding(.vertical, 4)
                .card(padding: 0)
                Toggle("Lire chaque étape à voix haute", isOn: $bindable.state.settings.readStepsAloud)
                    .tint(Color.brandFill)
                    .card(padding: 14)
                Text("L'écran reste allumé pendant que vous cuisinez.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
    }

    private func checkRow(_ ingredient: RecipeIngredient) -> some View {
        let done = checked.contains(ingredient.id)
        return Button {
            withAnimation(.snappy) {
                if done { checked.remove(ingredient.id) } else { checked.insert(ingredient.id) }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(done ? Color.brand : Color.secondary)
                Text(ingredient.name)
                    .foregroundStyle(done ? Color.secondary : Color.primary)
                Spacer(minLength: 8)
                Text(ingredient.amount(scale: scale))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(done ? .isSelected : [])
    }

    private func stepPage(index: Int, step: String) -> some View {
        let used = RecipeEngine.ingredients(of: step, in: recipe)
        let stepTimers = RecipeEngine.timers(in: step)
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(step)
                    .font(.title.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("cookingStepText")
                if !used.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(used) { ingredient in
                            let amount = ingredient.amount(scale: scale)
                            Text(amount.isEmpty ? ingredient.name : "\(amount) · \(ingredient.name)")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Look.surface, in: .capsule)
                        }
                    }
                }
                ForEach(stepTimers) { timer in
                    Button {
                        CookingTimers.shared.start(seconds: timer.seconds,
                                                   label: "Étape \(index + 1) · \(timer.label)",
                                                   recipeName: recipe.name,
                                                   emoji: recipe.emoji,
                                                   alerts: !model.isUITest)
                    } label: {
                        WideLabel(title: "Minuteur de \(timer.label)", systemImage: "timer")
                    }
                    .secondaryButton()
                    .accessibilityIdentifier("startTimer")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }

    private var finish: some View {
        VStack(spacing: 12) {
            Text(recipe.emoji)
                .font(.system(size: 96))
                .accessibilityHidden(true)
            Text("Bon appétit !")
                .font(.largeTitle.bold())
            Text(recipe.name)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !recipe.id.hasPrefix("compose:") {
                let favorite = model.isFavorite(recipe: recipe.id)
                Button(favorite ? "Dans vos favoris" : "Ajouter aux favoris",
                       systemImage: favorite ? "star.fill" : "star") {
                    model.toggleFavorite(recipe: recipe.id)
                }
                .secondaryButton()
                .padding(.top, 12)
            }
        }
        .padding(24)
    }

    // MARK: Commandes

    private var nextTitle: String {
        if page == 0 { return "C'est parti" }
        if page < recipe.steps.count { return "Étape suivante" }
        if page == recipe.steps.count { return "Terminer" }
        return "Fermer"
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button("Étape précédente", systemImage: "chevron.left") { page = max(page - 1, 0) }
                .roundGlass(size: 32)
                .disabled(page == 0)
            Button {
                if page < lastPage { page += 1 } else { dismiss() }
            } label: {
                WideLabel(title: nextTitle)
            }
            .primaryButton()
            .accessibilityIdentifier("cookingNext")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func spoken(_ index: Int) -> String {
        "Étape \(index + 1). " + recipe.steps[index]
    }
}

/// Les minuteurs en cours, au-dessus des commandes. Seule cette barre est redessinée à chaque seconde.
private struct CookingTimersBar: View {
    @State private var now = Date()
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var timers: CookingTimers { CookingTimers.shared }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(timers.items) { item in chip(item) }
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 6)
        .accessibilityIdentifier("cookingTimers")
        .onReceive(tick) { date in
            now = date
            timers.cleanUp(now: date)
        }
        .sensoryFeedback(.success, trigger: timers.items.filter { $0.isFinished(at: now) }.count)
    }

    private func chip(_ item: CookingTimers.Item) -> some View {
        let finished = item.isFinished(at: now)
        return HStack(spacing: 10) {
            Image(systemName: finished ? "bell.fill" : "timer")
                .symbolEffect(.pulse, isActive: finished)
                .foregroundStyle(finished ? Color.white : Color.brand)
            VStack(alignment: .leading, spacing: 0) {
                Text(finished ? "Prêt !" : CookingTimers.clock(item.remaining(at: now)))
                    .font(.headline.monospacedDigit())
                Text(item.label)
                    .font(.caption)
                    .lineLimit(1)
                    .opacity(0.8)
            }
            CrossButton(title: "Arrêter ce minuteur") { timers.cancel(item.id) }
                .opacity(0.7)
        }
        .foregroundStyle(finished ? Color.white : Color.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(finished ? Color.brandFill : Look.surface, in: .capsule)
    }
}

private extension View {
    /// Bouton rond en verre, avec seulement son icône.
    func roundGlass(size: CGFloat = 24) -> some View {
        labelStyle(RoundIconStyle(size: size))
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
    }
}

private struct RoundIconStyle: LabelStyle {
    let size: CGFloat

    /// Le titre n'est pas affiché, mais VoiceOver le lit.
    func makeBody(configuration: Configuration) -> some View {
        Label(configuration)
            .labelStyle(.iconOnly)
            .font(.body.weight(.semibold))
            .frame(width: size, height: size)
    }
}

/// Disposition en lignes qui passent à la ligne (pastilles d'ingrédients).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var width: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: min(width, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            // Taille idéale (mesurée de même) : une taille exacte arrondie peut faire tronquer ou
            // replier le contenu (sur iOS 27, une étiquette n'affichait plus que son icône).
            view.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
