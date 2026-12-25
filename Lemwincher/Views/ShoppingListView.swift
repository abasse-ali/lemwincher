import SwiftUI

/// Onglet « Ma liste » : ce qu'il reste à acheter et à quel prix, puis le magasin le moins cher pour tout le panier.
struct ShoppingListView: View {
    @Environment(AppModel.self) private var model

    /// Relevés à moins de X km, par code produit.
    @State private var local: [String: [PriceObservation]] = [:]
    /// Relevés du pays (12 mois), par code produit : servent aux estimations par enseigne.
    @State private var national: [String: [PriceObservation]] = [:]
    /// Articles dont les prix sont déjà là pour cette zone : ils ne sont pas redemandés.
    @State private var priced: Set<String> = []
    @State private var pricedZone = ""
    @State private var loading = false
    /// Open Prices n'a répondu pour aucun article : ce n'est pas « aucun prix connu ».
    @State private var noAnswer = false

    @State private var path = NavigationPath()
    @State private var showShoppingDone = false
    @State private var askClear = false
    @State private var showAllStores = false
    /// Articles dépliés (produits précis affichés en dessous).
    @State private var expanded: Set<UUID> = []
    /// Article cherché sur le site d'une enseigne (navigateur intégré).
    @State private var captureRequest: CaptureRequest?
    /// Article coché dont le prix est inconnu : on demande combien il a coûté.
    @State private var pricePrompt: PricePrompt?
    @State private var promptAmount = ""

    struct CaptureRequest: Identifiable {
        let query: String
        var id: String { query }
    }

    struct PricePrompt: Identifiable {
        let itemID: UUID
        let name: String
        let quote: PurchaseQuote
        var id: UUID { itemID }
    }

    // MARK: Vue

    var body: some View {
        let toBuy = model.state.shoppingList.filter { !$0.checked }
        let bought = model.state.shoppingList.filter(\.checked)
        // Calculé une fois par affichage : il sert aux prix des articles, au budget et au classement des magasins.
        let basket = self.basket(for: toBuy)

        NavigationStack(path: $path) {
            List {
                Section {
                    QuickAddRows()
                }
                .listSectionSpacing(14)
                budgetSection(best: basket.stores.first)
                recallSection
                if model.state.shoppingList.isEmpty {
                    ContentUnavailableView {
                        Label("Votre liste est vide", systemImage: "cart")
                    } description: {
                        Text("Ajoutez vos produits ci-dessus : l'app vous dit où les acheter le moins cher.")
                    }
                    .listRowBackground(Color.clear)
                }
                toBuySection(toBuy, basket: basket)
                boughtSection(bought, basket: basket)
                if !toBuy.isEmpty {
                    storesSection(basket, count: toBuy.count)
                    splitSection(basket)
                    unknownSection(basket)
                }
            }
            .navigationTitle("Ma liste")
            .scrollDismissesKeyboard(.immediately)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    if !model.state.shoppingList.isEmpty { listMenu(bought: bought) }
                }
            }
            .confirmationDialog("Vider toute la liste ?", isPresented: $askClear, titleVisibility: .visible) {
                Button("Vider la liste", role: .destructive) {
                    withAnimation(.snappy) { model.state.shoppingList.removeAll() }
                }
            } message: {
                Text("Les dépenses déjà notées restent dans votre budget.")
            }
            .sheet(isPresented: $showShoppingDone) { shoppingDoneEditor(basket, count: toBuy.count) }
            .sheet(item: $captureRequest) { request in
                // Le site de l'enseigne la plus proche s'ouvre directement sur le produit.
                DriveCaptureView(query: request.query,
                                 preferredChain: DriveSite.nearest(in: model.storesByDistance())?.chainPrefix)
            }
            .alert("Combien l'avez-vous payé ?",
                   isPresented: Binding(get: { pricePrompt != nil }, set: { if !$0 { pricePrompt = nil } }),
                   presenting: pricePrompt) { prompt in
                TextField("Ex. : 2,29", text: $promptAmount)
                    .keyboardType(.decimalPad)
                Button("Ajouter au budget") { settle(prompt, amount: promptValue) }
                Button("Cocher sans dépense") { settle(prompt, amount: nil) }
                Button("Annuler", role: .cancel) {}
            } message: { prompt in
                Text("Le prix de « \(prompt.name) »\(prompt.quote.storeName.map { " chez \($0)" } ?? "") n'est pas connu.")
            }
            .sensoryFeedback(.selection, trigger: bought.count)
            .task(id: listKey) {
                async let recalls: Void = model.checkRecalls(for: model.state.shoppingList.map(\.pricedProduct.code))
                async let details: Void = model.enrichProducts()
                await loadPrices()
                _ = await (recalls, details)
            }
            .refreshable { await Task { await loadPrices(force: true) }.value }
            .appDestinations()
        }
    }

    private func listMenu(bought: [ShoppingItem]) -> some View {
        Menu("Plus", systemImage: "ellipsis") {
            ShareLink("Partager la liste", item: model.shoppingListText)
            Button("J'ai fait mes courses…", systemImage: "eurosign.circle") { showShoppingDone = true }
            Section {
                if !bought.isEmpty {
                    Button("Retirer les articles achetés", systemImage: "checkmark.circle") { removeBought() }
                }
                Button("Vider la liste…", systemImage: "trash", role: .destructive) { askClear = true }
            }
        }
    }

    // MARK: Budget et rappels

    /// Ce qui reste à dépenser ce mois-ci, et ce que coûterait la liste au meilleur magasin.
    private func budgetSection(best: StoreBasket?) -> some View {
        let summary = model.budgetSummary
        let currency = model.settings.currency
        return Section {
            Button {
                model.selectedTab = .budget
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Fmt.price(abs(summary.remaining), currency))
                            .font(.title2.bold())
                            .contentTransition(.numericText(value: summary.remaining))
                            .foregroundStyle(summary.remaining < 0 ? Color.red : Color.primary)
                        Text(summary.remaining < 0 ? "de trop ce mois-ci" : "à dépenser ce mois-ci")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    Track(value: summary.fraction, tone: summary.status == .over ? .alert : .good)
                    Text(best.map { basketText($0, remaining: summary.remaining, currency: currency) }
                         ?? "\(Fmt.price(summary.dailyAllowance, currency)) par jour jusqu'à la fin du mois")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .card()
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("listBudget")
            .clearListRow(top: 0, bottom: 0)
        }
    }

    private func basketText(_ best: StoreBasket, remaining: Double, currency: String) -> String {
        let basket = "Votre panier : \(Fmt.price(best.total, currency)) chez \(best.storeName)"
        guard best.total > remaining, remaining >= 0 else { return basket }
        return basket + ", soit \(Fmt.price(best.total - remaining, currency)) de trop"
    }

    @ViewBuilder
    private var recallSection: some View {
        let recalled = model.state.shoppingList.filter { model.recall(for: $0.pricedProduct.code) != nil }
        if !recalled.isEmpty {
            Section {
                ForEach(recalled) { item in
                    if let recall = model.recall(for: item.pricedProduct.code) {
                        RecallBanner(recall: recall, productName: item.product.name)
                    }
                }
            }
        }
    }

    // MARK: Articles

    @ViewBuilder
    private func toBuySection(_ items: [ShoppingItem], basket: BasketResult) -> some View {
        if !items.isEmpty {
            let bestLines = basket.bestLines
            let beginner = !model.state.shoppingList.contains { $0.checked || $0.choice != nil }
            Section {
                ForEach(items) { item in
                    row(item, line: bestLines[item.id], basket: basket)
                    if expanded.contains(item.id) {
                        ProductChoicesView(item: item,
                                           onOpen: { path.append($0) },
                                           onCapture: { captureRequest = CaptureRequest(query: $0) })
                            .listRowBackground(Color(.tertiarySystemGroupedBackground))
                    }
                }
            } header: {
                Text("À acheter")
            } footer: {
                if beginner {
                    Text("Touchez un article pour choisir le produit et comparer les prix. Cochez-le une fois acheté : son prix s'ajoute à vos dépenses.")
                }
            }
        }
    }

    @ViewBuilder
    private func boughtSection(_ items: [ShoppingItem], basket: BasketResult) -> some View {
        if !items.isEmpty {
            let spent = items.compactMap { model.listExpense(for: $0)?.amount }.reduce(0, +)
            Section {
                ForEach(items) { item in
                    row(item, line: nil, basket: basket)
                }
            } header: {
                HStack {
                    Text("Achetés")
                    Spacer()
                    Button("Retirer") { removeBought() }
                        .font(.subheadline)
                }
            } footer: {
                if spent > 0 {
                    Text("\(Fmt.price(spent, model.settings.currency)) ajoutés à vos dépenses du mois.")
                }
            }
        }
    }

    private func row(_ item: ShoppingItem, line: BasketLine?, basket: BasketResult) -> some View {
        ShoppingRow(item: item, line: line,
                    expense: model.listExpense(for: item),
                    currency: model.settings.currency,
                    expanded: expanded.contains(item.id),
                    onToggle: { toggle(item, basket: basket) },
                    onQuantity: { model.setQuantity($0, of: item.id) },
                    onExpand: { expand(item) })
            // Glisser la ligne vers la droite : acheté (dépense) ou pas acheté.
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button(item.checked ? "Pas acheté" : "Acheté",
                       systemImage: item.checked ? "arrow.uturn.backward" : "checkmark") { toggle(item, basket: basket) }
                    .tint(item.checked ? Color.gray : Color.brandFill)
            }
            .swipeActions(edge: .trailing) {
                Button("Supprimer", systemImage: "trash", role: .destructive) {
                    withAnimation(.snappy) { model.state.shoppingList.removeAll { $0.id == item.id } }
                }
            }
        // Pas d'identifiant ici : il écraserait ceux des boutons à l'intérieur (cases, quantité).
    }

    /// Cocher = acheté : le prix devient une dépense du mois. Décocher la retire.
    private func toggle(_ item: ShoppingItem, basket: BasketResult) {
        if item.checked {
            withAnimation(.snappy) { model.uncheckListItem(item.id) }
            return
        }
        let quote = basket.purchaseQuote(for: item.id, here: model.storeAtCurrentPosition())
        let prompt = PricePrompt(itemID: item.id, name: item.pricedProduct.name, quote: quote)
        if let unit = quote.unitPrice {
            settle(prompt, amount: unit * Double(item.quantity))
        } else {
            promptAmount = quote.hint.map { Fmt.amount($0 * Double(item.quantity)) } ?? ""
            pricePrompt = prompt
        }
    }

    /// Coche l'article, avec sa dépense si on connaît le montant.
    private func settle(_ prompt: PricePrompt, amount: Double?) {
        withAnimation(.snappy) {
            expanded.remove(prompt.itemID)
            model.checkListItem(prompt.itemID, amount: amount,
                                storeName: amount == nil ? nil : prompt.quote.storeName,
                                store: amount == nil ? nil : prompt.quote.store)
        }
    }

    private var promptValue: Double? {
        let value = Double(promptAmount.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: ""))
        guard let value, value > 0, value < 10_000 else { return nil }
        return value
    }

    /// Déplier un article lance la recherche de ses produits précis.
    private func expand(_ item: ShoppingItem) {
        guard !item.checked else { return }
        withAnimation(.snappy) {
            if expanded.remove(item.id) == nil { expanded.insert(item.id) }
        }
        if expanded.contains(item.id) {
            Task { await model.loadSuggestions(for: item.product.name) }
        }
    }

    private func removeBought() {
        withAnimation(.snappy) { model.state.shoppingList.removeAll(where: \.checked) }
    }

    /// « J'ai fait mes courses » : dépense pré-remplie avec le meilleur magasin et le total
    /// des articles pas encore cochés (les cochés sont déjà dans le budget).
    private func shoppingDoneEditor(_ basket: BasketResult, count: Int) -> some View {
        let best = basket.stores.first
        let prefill = Expense(amount: ((best?.total ?? 0) * 100).rounded() / 100,
                              date: Date(),
                              storeName: best?.store?.name ?? best?.storeName,
                              storeID: best?.store?.id,
                              chainKey: best?.store?.chainKey,
                              category: .groceries,
                              note: "Liste de courses",
                              itemCount: count,
                              fromList: true)
        return ExpenseEditor(expense: nil, prefill: prefill, clearOptionLabel: "Vider la liste de courses") {
            model.state.shoppingList.removeAll()
        }
    }

    // MARK: Où faire mes courses

    private func storesSection(_ basket: BasketResult, count: Int) -> some View {
        @Bindable var bindable = model
        let favorites = Set(model.state.settings.favoriteStores.map(\.id))
        let shown = basket.stores.prefix(showAllStores ? 12 : 4)
        return Section {
            if !favorites.isEmpty {
                Toggle("Seulement mes magasins", isOn: $bindable.state.settings.favoritesOnly)
            }
            if basket.stores.isEmpty {
                if loading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Comparaison des prix…").foregroundStyle(.secondary)
                    }
                } else if noAnswer {
                    TroubleLabel(text: "Prix indisponibles : Open Prices ne répond pas.")
                    Button("Réessayer") { Task { await loadPrices() } }
                } else {
                    Text("Aucun prix connu pour ces articles près de vous.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                let row = StoreBasketRow(basket: entry, itemCount: count, currency: model.settings.currency,
                                         best: index == 0,
                                         distance: entry.store?.distance(from: model.referenceLocation),
                                         favorite: favorites.contains(entry.storeKey))
                if let store = entry.store {
                    NavigationLink(value: store) { row }
                } else {
                    row
                }
            }
            if basket.stores.count > 4 && !showAllStores {
                Button("Voir plus de magasins") {
                    withAnimation(.snappy) { showAllStores = true }
                }
            }
        } header: {
            Text("Où faire mes courses")
        } footer: {
            if !basket.stores.isEmpty {
                Text("De vrais prix relevés dans ces magasins ou, à défaut, dans un autre de la même enseigne.")
            }
        }
    }

    /// Chaque article là où il est le moins cher, magasin par magasin.
    @ViewBuilder
    private func splitSection(_ basket: BasketResult) -> some View {
        let currency = model.settings.currency
        if basket.bestSplitStoreCount > 1 {
            Section {
                ForEach(basket.splitStops) { stop in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stop.storeName).font(.headline).lineLimit(1)
                            Text(stop.lines.map { line in
                                (line.item.quantity > 1 ? "\(line.item.quantity) × " : "") + line.item.pricedProduct.name
                            }.joined(separator: ", "))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                        Spacer(minLength: 8)
                        Text(Fmt.price(stop.total, currency))
                            .font(.headline.monospacedDigit())
                            .fixedSize()
                    }
                    .accessibilityElement(children: .combine)
                }
                LabeledContent {
                    Text(Fmt.price(basket.bestSplitTotal, currency))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Color.brand)
                } label: {
                    Text("Total").font(.headline)
                }
            } header: {
                Text("En combinant \(basket.bestSplitStoreCount) magasins")
            } footer: {
                if let saving = basket.splitSaving {
                    Text("\(Fmt.price(saving, currency)) de moins que dans un seul magasin.")
                }
            }
        }
    }

    @ViewBuilder
    private func unknownSection(_ basket: BasketResult) -> some View {
        if !basket.unknown.isEmpty && !loading && !noAnswer {
            Section {
                Text(basket.unknown.map(\.product.name).joined(separator: ", "))
                    .foregroundStyle(.secondary)
            } header: {
                Text("Sans prix connu")
            } footer: {
                Text("Choisissez le produit précis, ou notez son prix en magasin.")
            }
        }
    }

    // MARK: Calcul du panier

    /// Comparatif des articles qui restent à acheter (les articles cochés sont déjà payés, et comptés au budget).
    private func basket(for items: [ShoppingItem]) -> BasketResult {
        guard !items.isEmpty else { return BasketResult() }
        let reference = model.referenceLocation
        let radius = model.radiusMeters
        let currency = model.settings.currency
        let country = model.country
        let codes = Set(items.map(\.pricedProduct.code))

        var localByCode = local.filter { codes.contains($0.key) }
            .mapValues { list in list.filter { $0.currency == currency } }
        let mine = PriceEngine.observations(from: model.state.myPrices.filter { codes.contains($0.product.code) })
        for obs in mine where obs.currency == currency {
            if let distance = obs.distance(from: reference), distance > radius { continue }
            localByCode[obs.productCode, default: []].append(obs)
        }

        var estimatesByCode: [String: [ChainEstimate]] = [:]
        for (code, list) in national where codes.contains(code) {
            estimatesByCode[code] = ChainStats.estimates(from: PriceEngine.filter(list, country: country, currency: currency),
                                                         near: reference)
        }

        return PriceEngine.basket(items: items,
                                  localByCode: localByCode,
                                  estimatesByCode: estimatesByCode,
                                  candidates: candidateStores(localByCode: localByCode))
    }

    /// Magasins comparés : ceux qui ont de vrais relevés, le plus proche de chaque enseigne et les favoris.
    private func candidateStores(localByCode: [String: [PriceObservation]]) -> [Store] {
        let storesByID = Dictionary(model.stores.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let favorites = model.state.settings.favoriteStores
        var result: [String: Store] = [:]
        for obs in localByCode.values.joined() where result[obs.storeKey] == nil {
            if let store = storesByID[obs.storeKey] ?? obs.store { result[store.id] = store }
        }
        for store in Array(model.nearestStoreByChain.values) + favorites where result[store.id] == nil {
            result[store.id] = store
        }
        guard model.state.settings.favoritesOnly && !favorites.isEmpty else { return Array(result.values) }
        let ids = Set(favorites.map(\.id))
        return result.values.filter { ids.contains($0.id) }
    }

    // MARK: Chargement

    /// Change quand les articles à acheter ou la zone changent : cherche les prix qui manquent.
    private var listKey: String {
        model.state.shoppingList.filter { !$0.checked }.map(\.pricedProduct.code).sorted().joined(separator: ",")
            + "#" + model.locationKey
    }

    /// Cherche les prix des articles pas encore connus (tous si `force`) ; chacun s'affiche dès qu'il arrive.
    private func loadPrices(force: Bool = false) async {
        let zone = model.locationKey
        if force || zone != pricedZone {
            priced.removeAll()
            pricedZone = zone
        }
        let codes = Set(model.state.shoppingList.filter { !$0.checked }.map(\.pricedProduct).filter { !$0.isCustom }.map(\.code))
        let wanted = codes.subtracting(priced)
        noAnswer = false
        guard !wanted.isEmpty else {
            loading = false
            return
        }
        let latitude = model.referenceLocation?.coordinate.latitude
        let longitude = model.referenceLocation?.coordinate.longitude
        let radius = model.settings.radiusKm

        loading = true
        await withTaskGroup(of: (String, [OPPrice]?, [OPPrice]?).self) { group in
            for code in wanted {
                group.addTask {
                    async let country = try? await OpenPricesAPI.nationalPrices(productCode: code)
                    var near: [OPPrice]? = []
                    if let latitude, let longitude {
                        near = try? await OpenPricesAPI.pricesNear(productCode: code, lat: latitude, lon: longitude, radiusKm: radius)
                    }
                    return (code, near, await country)
                }
            }
            for await (code, near, country) in group {
                if Task.isCancelled { return }
                if let near { local[code] = PriceEngine.observations(from: near) }
                if let country { national[code] = PriceEngine.observations(from: country) }
                // Un serveur qui n'a pas répondu : redemandé au prochain passage.
                if near != nil && country != nil { priced.insert(code) }
            }
        }
        if Task.isCancelled { return }
        loading = false
        noAnswer = priced.isDisjoint(with: wanted)
    }
}

// MARK: - Ajout rapide

/// Ajouter un produit : texte libre, code-barres tapé ou scanné ; les produits déjà vus sont proposés pendant la saisie.
/// À part, pour que la frappe ne redessine pas toute la liste.
private struct QuickAddRows: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var showScanner = false
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus")
                .font(.headline)
                .foregroundStyle(Color.brand)
                .accessibilityHidden(true)
            TextField("Ajouter un produit", text: $text)
                .focused($typing)
                .submitLabel(.done)
                .onSubmit(submit)
                .accessibilityIdentifier("quickAddField")
            Button {
                showScanner = true
            } label: {
                Image(systemName: "barcode.viewfinder")
                    .font(.title3)
                    .foregroundStyle(Color.brand)
                    .frame(width: 34, height: 30)
                    .easyToTap()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Scanner un code-barres")
        }
        .sheet(isPresented: $showScanner) {
            BarcodeScannerSheet { code in
                showScanner = false
                add(code)
            }
        }
        ForEach(matches) { product in
            Button {
                text = ""
                withAnimation(.snappy) { model.addToList(product) }
            } label: {
                ProductRow(product: product)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    /// Produits déjà consultés ou relevés dont le nom correspond à la saisie (3 au plus).
    private var matches: [Product] {
        let query = SuggestionEngine.normalize(text.trimmed)
        guard query.count >= 2 else { return [] }
        var found: [Product] = []
        for product in model.state.recentProducts + model.state.myPrices.map(\.product) {
            guard SuggestionEngine.normalize(product.name).contains(query), !model.isInList(product),
                  !found.contains(where: { $0.code == product.code }) else { continue }
            found.append(product)
            if found.count == 3 { break }
        }
        return found
    }

    /// Le clavier reste ouvert pour l'article suivant ; « OK » sans rien écrire le ferme.
    private func submit() {
        let value = text.trimmed
        text = ""
        guard !value.isEmpty else { return }
        add(value)
        typing = true
    }

    private func add(_ value: String) {
        guard value.isBarcodeLike else {
            withAnimation(.snappy) { model.addToList(.custom(named: value)) }
            return
        }
        withAnimation(.snappy) { model.addToList(Product(code: value, name: value)) }
        // Nom, marque et photo du produit à partir du code-barres.
        Task {
            if let found = await ProductLookup.lookup(code: value) { model.updateListProduct(found) }
        }
    }
}

// MARK: - Lignes

/// Un article : case, photo, nom (à toucher pour choisir le produit précis), prix et quantité.
struct ShoppingRow: View {
    let item: ShoppingItem
    /// Meilleur prix trouvé (magasin compris).
    var line: BasketLine? = nil
    /// Dépense d'un article déjà acheté.
    var expense: Expense? = nil
    let currency: String
    var expanded = false
    let onToggle: () -> Void
    let onQuantity: (Int) -> Void
    let onExpand: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: item.checked ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.checked ? Color.brand : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30, height: 44)
                    .easyToTap()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.checked ? "Acheté (décocher)" : "Cocher : acheté")
            .accessibilityIdentifier("checkItem")

            HStack(spacing: 12) {
                ProductThumb(url: item.choice?.imageURL ?? item.product.imageURL, size: 44, name: item.product.name)
                    .opacity(item.checked ? 0.5 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.product.name)
                        .strikethrough(item.checked)
                        .foregroundStyle(item.checked ? Color.secondary : Color.primary)
                        .lineLimit(2)
                    details
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
            .onTapGesture(perform: onExpand)

            VStack(alignment: .trailing, spacing: 6) {
                if let expense {
                    Text(Fmt.price(expense.amount, currency))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .accessibilityIdentifier("itemExpense")
                } else if let line {
                    Text(Fmt.price(line.subtotal, line.currency))
                        .font(.headline.monospacedDigit())
                        .contentTransition(.numericText())
                        .fixedSize()
                        .accessibilityIdentifier("itemPrice")
                }
                QuantityControl(quantity: item.quantity, onChange: onQuantity)
            }
        }
    }

    /// Le produit choisi (ou l'invitation à le choisir), puis où il est le moins cher.
    @ViewBuilder
    private var details: some View {
        if let choice = item.choice {
            Text(choice.name)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } else if item.product.isCustom && !item.checked {
            Text(expanded ? "Fermer" : "Choisir le produit")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.brand)
        }
        let more = Fmt.join((item.choice ?? item.product).brand, place)
        if !more.isEmpty {
            Text(more)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
    }

    private var place: String? {
        if item.checked { return expense?.storeName }
        guard let line else { return nil }
        return Fmt.join(line.isEstimate ? "vu dans un autre \(line.chainName ?? line.storeName)" : line.storeName,
                        item.quantity > 1 ? "\(Fmt.price(line.price, line.currency)) l'unité" : nil)
    }
}

/// Quantité : − 2 + (plus compact qu'un Stepper).
struct QuantityControl: View {
    let quantity: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button {
                onChange(quantity - 1)
            } label: {
                Image(systemName: "minus")
                    .frame(width: 32, height: 30)
                    .easyToTap()
            }
            .disabled(quantity <= 1)
            .accessibilityLabel("Moins")

            Text("\(quantity)")
                .monospacedDigit()
                .foregroundStyle(.primary)
                .frame(minWidth: 18)

            Button {
                onChange(quantity + 1)
            } label: {
                Image(systemName: "plus")
                    .frame(width: 32, height: 30)
                    .easyToTap()
            }
            .disabled(quantity >= 99)
            .accessibilityLabel("Plus")
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.borderless)
        .background(Look.fill, in: .capsule)
        .fixedSize()
    }
}

/// Un magasin et le total du panier : ce qu'on y trouve, ce qui manque.
struct StoreBasketRow: View {
    let basket: StoreBasket
    let itemCount: Int
    let currency: String
    let best: Bool
    let distance: Double?
    var favorite = false

    /// « 4 articles, dont 2 vus dans un autre Carrefour City », « 3 articles sur 4, vus dans un autre E.Leclerc ».
    private var found: String {
        let count = basket.lines.count
        let articles = "\(count) article\(count > 1 ? "s" : "")" + (count == itemCount ? "" : " sur \(itemCount)")
        let elsewhere = basket.estimateCount
        guard elsewhere > 0 else { return articles }
        let seen = "vu\(elsewhere > 1 ? "s" : "") dans un autre \(basket.store?.chainName ?? "magasin")"
        return articles + (elsewhere == count ? ", \(seen)" : ", dont \(elsewhere) \(seen)")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StoreLogo(url: basket.store?.displayLogoURL, size: 44, chainKey: basket.store?.chainKey)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(basket.storeName).font(.headline).lineLimit(2)
                    if favorite { FavoriteMark() }
                }
                HStack(spacing: 6) {
                    if best {
                        Text("Meilleur choix")
                            .fontWeight(.medium)
                            .foregroundStyle(Color.brand)
                    }
                    if let distance {
                        Text(Fmt.distance(distance)).foregroundStyle(.secondary)
                    }
                }
                .font(.footnote)
                Group {
                    Text(found)
                    if !basket.missing.isEmpty {
                        Text("Sans prix : " + basket.missing.map(\.product.name).joined(separator: ", "))
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            }
            Spacer(minLength: 8)
            Text(Fmt.price(basket.total, currency))
                .font(.headline.monospacedDigit())
                .foregroundStyle(best ? Color.brand : Color.primary)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Produits précis sous un article

/// Sous un article (« Œufs ») : les produits correspondants avec leur meilleur prix, à choisir.
struct ProductChoicesView: View {
    @Environment(AppModel.self) private var model
    let item: ShoppingItem
    /// Ouvre la fiche d'un produit.
    let onOpen: (Product) -> Void
    /// Ouvre le site d'une enseigne sur ce produit (pour capturer ses prix).
    let onCapture: (String) -> Void

    /// Ce qu'on cherche : le nom noté par l'utilisateur.
    private var query: String { item.product.name }

    var body: some View {
        @Bindable var bindable = model
        let results = model.suggestionResults(for: query)
        let merged = SuggestionEngine.merge(personal: model.personalSuggestions(for: query), remote: results.items)
            .filter { model.dietAllows($0.product) }
        // Par prix, ou du meilleur rapport quantité/prix au moins bon (au kilo, sinon à la pièce).
        let byValue = model.settings.suggestionSort == .value
        let items = byValue ? SuggestionEngine.sortedByValue(merged) : merged
        let basis = byValue ? SuggestionEngine.valueBasis(merged) : nil
        Group {
            if merged.filter({ $0.offer != nil }).count >= 2 {
                Picker("Trier par", selection: $bindable.state.settings.suggestionSort) {
                    ForEach(SuggestionSort.allCases) { sort in
                        Text(sort.label).tag(sort)
                    }
                }
                .pickerStyle(.menu)
                .font(.subheadline)
                .accessibilityIdentifier("suggestionSort")
            }
            if let choice = item.choice, !items.contains(where: { $0.product.code == choice.code }) {
                Button("Ne plus choisir « \(choice.name) »", role: .destructive) { model.choose(nil, for: item.id) }
                    .font(.subheadline)
            }
            if (results.pricesUnavailable || results.catalogUnavailable) && !results.loading {
                HStack(spacing: 10) {
                    TroubleLabel(text: results.pricesUnavailable ? "Prix indisponibles : Open Prices ne répond pas."
                                                                 : "Le catalogue des produits ne répond pas.")
                    Spacer(minLength: 4)
                    Button("Réessayer") {
                        Task { await model.loadSuggestions(for: query) }
                    }
                    .buttonStyle(.borderless)
                    .font(.subheadline.weight(.medium))
                }
            }
            if results.loaded && items.isEmpty && !results.pricesUnavailable && !results.catalogUnavailable {
                Text("Aucun produit trouvé pour « \(query) ».")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(items) { suggestion in
                let chosen = item.choice?.code == suggestion.product.code
                SuggestionRow(suggestion: suggestion, chosen: chosen, valueBasis: basis,
                              onChoose: { model.choose(chosen ? nil : suggestion.product, for: item.id) },
                              onOpen: { onOpen(suggestion.product) })
            }
            // Toujours au moins une ligne tant que tout n'est pas là (une zone vide ne se chargerait jamais).
            // La recherche continue si on replie l'article.
            if !results.loaded {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(items.isEmpty ? "Recherche des produits et de leurs prix…" : "Recherche d'autres produits…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .onAppear { Task { await model.loadSuggestions(for: query) } }
            }
            if results.hasMore {
                Button {
                    Task { await model.loadSuggestions(for: query, more: true) }
                } label: {
                    HStack {
                        Text("Plus de produits")
                        Spacer()
                        if results.loading { ProgressView() }
                    }
                    .font(.subheadline)
                }
                .disabled(results.loading)
                .accessibilityIdentifier("moreSuggestions")
            }
            if results.loaded {
                Button {
                    onCapture(query)
                } label: {
                    InlineLabel("Prix du jour sur le site d'une enseigne", systemImage: "safari", spacing: 8)
                        .font(.subheadline)
                }
                .accessibilityIdentifier("captureFromSite")
            }
        }
    }
}

/// Un produit précis : toucher = le choisir, (i) = sa fiche.
struct SuggestionRow: View {
    let suggestion: ProductSuggestion
    let chosen: Bool
    /// Tri « Rapport quantité/prix » : l'unité comparée.
    var valueBasis: ValueBasis? = nil
    let onChoose: () -> Void
    let onOpen: () -> Void

    /// « 7,99 €/kg », « 0,80 € la pièce » : dans l'unité du tri, sinon la première connue.
    private var unitText: String? {
        guard let offer = suggestion.offer else { return nil }
        let item = ValueItem(id: suggestion.id, product: suggestion.product, price: offer.price, currency: offer.currency)
        let bases = [valueBasis].compactMap { $0 } + ValueBasis.allCases
        for basis in bases {
            guard let unit = item.unitPrice(basis), basis != .piece || (item.pack.count ?? 0) > 1 else { continue }
            return ValueCompare.unitPriceText(unit, basis: basis, currency: offer.currency)
        }
        return nil
    }

    /// Où et quand ce prix a été relevé : « Lidl Minimes · 1,2 km · hier », « E.Leclerc Rouen · 640 km · 12 nov. 2026 ».
    private var placeText: String? {
        suggestion.offer?.place
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onChoose) {
                HStack(spacing: 10) {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(chosen ? Color.brand : Color.secondary)
                    ProductThumb(url: suggestion.product.imageURL, size: 40, name: suggestion.product.name)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(suggestion.product.name)
                            .font(.subheadline)
                            .foregroundStyle(Color.primary)
                            .lineLimit(2)
                        let details = Fmt.join(suggestion.product.brand, suggestion.product.quantity)
                        if !details.isEmpty {
                            Text(details)
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                                .lineLimit(1)
                        }
                        if let placeText {
                            // Deux lignes : le magasin ET la date du relevé doivent rester visibles.
                            Text(placeText)
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                                .lineLimit(2)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Le prix garde toujours sa largeur ; c'est le nom qui se raccourcit.
                    price
                        .fixedSize()
                        .layoutPriority(2)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityIdentifier("suggestion")

            Button(action: onOpen) {
                Image(systemName: "info.circle")
                    .font(.title3)
                    .frame(width: 30, height: 44)
                    .easyToTap()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Fiche et prix de ce produit")
        }
    }

    @ViewBuilder
    private var price: some View {
        if let offer = suggestion.offer {
            VStack(alignment: .trailing, spacing: 1) {
                Text(Fmt.price(offer.price, offer.currency))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.primary)
                if let unitText {
                    Text(unitText)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
        } else if let grade = suggestion.nutriScore {
            NutriScoreTag(grade: grade)
        }
    }
}
