import SwiftUI

/// Onglet "Produits" : rayons, recherche (nom ou code-barres) dans tout le catalogue, suivis, rappels.
struct SearchView: View {
    @Environment(AppModel.self) private var model

    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var results: [OPProduct] = []
    @State private var searching = false
    @State private var searchError: String? = nil
    // Catalogue complet (Open Food Facts), page par page.
    @State private var catalog: [CatalogItem] = []
    @State private var catalogPage = 0
    @State private var catalogHasMore = false
    @State private var catalogLoading = false
    @State private var catalogTotal = 0
    @State private var catalogError: String? = nil
    @State private var recent: [PriceObservation] = []
    /// Zone et heure de ces derniers prix : ils ne sont pas redemandés à chaque retour sur l'onglet.
    @State private var recentLoaded: (zone: String, date: Date)? = nil
    @State private var showScanner = false

    private var trimmedQuery: String { query.trimmed }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if trimmedQuery.isEmpty {
                    idleContent
                } else {
                    searchContent
                }
            }
            .navigationTitle("Produits")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Produit, marque ou code-barres")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Scanner", systemImage: "barcode.viewfinder") { showScanner = true }
                }
            }
            .sheet(isPresented: $showScanner) {
                BarcodeScannerSheet { code in
                    showScanner = false
                    path.append(Product(code: code, name: code))
                }
            }
            .loads(for: query) {
                await search()
                return searchError == nil && catalogError == nil
            }
            .task(id: model.locationKey) {
                async let prices: Void = loadRecentIfNeeded()
                async let recalls: Void = model.refreshRecalls()
                await model.checkRecalls(for: model.state.recentProducts.map(\.code) + model.state.watchlist.map(\.id))
                _ = await (prices, recalls)
                await refreshWatchlistIfNeeded()
                await model.enrichProducts()
            }
            .refreshable {
                await Task {
                    await loadRecent()
                    await model.checkWatchlist(notify: false)
                }.value
            }
            .appDestinations()
        }
    }

    /// Vérifie les prix suivis au plus une fois toutes les 3 heures quand l'app est ouverte.
    private func refreshWatchlistIfNeeded() async {
        if let last = model.watchlistLastChecked, Date().timeIntervalSince(last) < 3 * 3600 { return }
        await model.checkWatchlist(notify: false)
    }

    // MARK: Produits suivis

    @ViewBuilder
    private var watchlistSection: some View {
        if !model.state.watchlist.isEmpty {
            Section {
                ForEach(model.state.watchlist) { item in
                    NavigationLink(value: item.product) {
                        WatchRow(item: item, currency: model.settings.currency)
                    }
                }
                .onDelete { offsets in
                    model.state.watchlist.remove(atOffsets: offsets)
                }
            } header: {
                HStack {
                    Text("Prix suivis")
                    Spacer()
                    if model.watchChecking {
                        Spinner().controlSize(.small)
                    }
                }
            } footer: {
                Text("Meilleur prix des 60 derniers jours près de vous. Une notification vous prévient des baisses.")
            }
        }
    }

    /// Lien vers les rappels de produits du département ; en rouge si l'un de vos produits est concerné.
    private var recallsSection: some View {
        let mine = Set((model.state.shoppingList.map(\.pricedProduct.code) + model.state.recentProducts.map(\.code)
                        + model.state.watchlist.map(\.id))
            .filter { model.recall(for: $0) != nil })
        let count = model.localRecalls.count
        return Section {
            NavigationLink {
                RecallsView()
            } label: {
                LabeledContent {
                    if !mine.isEmpty {
                        Text(mine.count == 1 ? "1 de vos produits" : "\(mine.count) de vos produits")
                            .foregroundStyle(.red)
                    } else if count > 0 {
                        Text("\(count) ce mois-ci")
                    }
                } label: {
                    Label("Rappels de produits", systemImage: "exclamationmark.shield")
                }
            }
            .accessibilityIdentifier("recallsLink")
        }
    }

    // MARK: Contenu

    @ViewBuilder
    private var idleContent: some View {
        Section {
            HStack(spacing: 12) {
                Button {
                    showScanner = true
                } label: {
                    ActionCard(title: "Scanner", subtitle: "Son prix dans chaque magasin", systemImage: "barcode.viewfinder")
                }
                .accessibilityIdentifier("scanTile")

                Button {
                    path.append(ValueCompareRoute())
                } label: {
                    ActionCard(title: "Comparer", subtitle: "Le moins cher au kilo ou au litre", systemImage: "scalemass")
                }
                .accessibilityIdentifier("compareLink")
            }
            .buttonStyle(PressStyle())
            .clearListRow(top: 0, bottom: 0)
        }

        Section("Rayons") {
            RayonGrid { path.append($0) }
                .clearListRow(top: 0, bottom: 0)
        }

        TrackedPagesSection()

        watchlistSection

        if !model.state.recentProducts.isEmpty {
            Section("Consultés récemment") {
                ForEach(model.state.recentProducts.prefix(6)) { product in
                    NavigationLink(value: product) {
                        ProductRow(product: product,
                                   subtitle: model.recall(for: product.code) != nil ? "Produit rappelé" : nil)
                    }
                    .accessibilityIdentifier("recentProduct")
                }
            }
        }

        recallsSection

        if !recent.isEmpty {
            Section("Derniers prix relevés près de vous") {
                ForEach(recent.prefix(10)) { obs in
                    NavigationLink(value: obs.product) {
                        ObservationRow(obs: obs, showStore: true, distance: obs.distance(from: model.referenceLocation))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var searchContent: some View {
        if trimmedQuery.isBarcodeLike {
            Section {
                NavigationLink(value: Product(code: trimmedQuery, name: trimmedQuery)) {
                    Label("Voir le produit \(trimmedQuery)", systemImage: "barcode")
                }
            }
        }

        let mine = localMatches
        if !mine.isEmpty {
            Section("Mes produits") {
                ForEach(mine) { product in
                    NavigationLink(value: product) {
                        ProductRow(product: product)
                    }
                }
            }
        }

        if !trimmedQuery.isBarcodeLike {
            Section {
                if searching && results.isEmpty {
                    HStack(spacing: 10) {
                        Spinner()
                        Text("Recherche…").foregroundStyle(.secondary)
                    }
                }
                if let searchError {
                    TroubleLabel(text: searchError)
                }
                ForEach(results.filter { model.dietAllows($0.asProduct()) }, id: \.code) { item in
                    NavigationLink(value: item.asProduct()) {
                        ProductRow(product: item.asProduct(),
                                   subtitle: item.priceCount.map { "\($0) prix relevé\($0 > 1 ? "s" : "")" })
                    }
                }
                if !searching && results.isEmpty && searchError == nil && trimmedQuery.count >= 2 {
                    Text("Aucun prix relevé pour cette recherche.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Avec des prix relevés")
            }

            catalogSection
        }
    }

    /// Tous les produits vendus en France qui correspondent (sans ceux déjà listés au-dessus).
    @ViewBuilder
    private var catalogSection: some View {
        let pricedCodes = Set(results.map(\.code))
        let others = catalog.filter { !pricedCodes.contains($0.id) && model.dietAllows($0.product) }
        Section {
            if catalogLoading && catalog.isEmpty {
                HStack(spacing: 10) {
                    Spinner()
                    Text("Recherche dans le catalogue…").foregroundStyle(.secondary)
                }
            }
            ForEach(others) { item in
                NavigationLink(value: item.product) {
                    CatalogRow(item: item)
                }
                .onAppear {
                    if item.id == others.last?.id { Task { await loadMoreCatalog() } }
                }
            }
            if catalogLoading && !catalog.isEmpty {
                HStack {
                    Spacer()
                    Spinner()
                    Spacer()
                }
            }
            if let catalogError, !catalogLoading {
                TroubleLabel(text: catalogError)
                Button("Réessayer") { Task { await loadMoreCatalog() } }
            } else if !catalogLoading && catalog.isEmpty && trimmedQuery.count >= 2 {
                Text("Aucun produit trouvé. Essayez un autre mot ou scannez le code-barres.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            // Le service s'arrête de compter à 10 000.
            Text(catalogTotal > 0 ? "Tous les produits (\(catalogTotal >= 10_000 ? "plus de " : "")\(Fmt.count(catalogTotal)))"
                                  : "Tous les produits")
        }
    }

    /// Produits de mes relevés dont le nom correspond.
    private var localMatches: [Product] {
        let q = SuggestionEngine.normalize(trimmedQuery)
        guard q.count >= 2 else { return [] }
        var seen = Set<String>()
        var found: [Product] = []
        for product in model.state.myPrices.map(\.product) + model.state.shoppingList.map(\.product)
        where !seen.contains(product.code) && SuggestionEngine.normalize(product.name).contains(q) {
            seen.insert(product.code)
            found.append(product)
        }
        return found
    }

    // MARK: Chargement

    private func search() async {
        let q = trimmedQuery
        catalog = []
        catalogPage = 0
        catalogHasMore = false
        catalogTotal = 0
        catalogLoading = false
        catalogError = nil
        guard q.count >= 2, !q.isBarcodeLike else {
            results = []
            searching = false
            searchError = nil
            return
        }
        searching = true
        searchError = nil
        try? await Task.sleep(for: .milliseconds(450))
        if Task.isCancelled { return }
        // Les deux recherches ensemble : chacune s'affiche dès qu'elle a répondu.
        catalogHasMore = true
        async let catalogDone: Void = loadMoreCatalog()
        do {
            let found = try await OpenPricesAPI.searchProducts(q)
            if Task.isCancelled { return }
            results = found
        } catch {
            if Task.isCancelled || error.isCancellation { return }
            results = []
            searchError = "Recherche impossible : \(error.localizedDescription)"
        }
        searching = false
        await catalogDone
    }

    /// Page suivante du catalogue complet pour la recherche en cours.
    private func loadMoreCatalog() async {
        let q = trimmedQuery
        guard catalogHasMore, !catalogLoading, q.count >= 2, !q.isBarcodeLike else { return }
        catalogLoading = true
        defer { catalogLoading = false }
        do {
            let page = try await CatalogAPI.search(text: q, rayon: nil, page: catalogPage + 1)
            guard q == trimmedQuery else { return }
            let known = Set(catalog.map(\.id))
            catalog += page.items.filter { !known.contains($0.id) }
            catalogPage = page.page
            catalogTotal = page.total
            catalogHasMore = page.hasMore && !page.items.isEmpty
            catalogError = nil
        } catch {
            guard q == trimmedQuery, !error.isCancellation else { return }
            catalogError = "Catalogue indisponible : \(error.localizedDescription)"
        }
    }

    private func loadRecentIfNeeded() async {
        if let recentLoaded, recentLoaded.zone == model.locationKey, Date().timeIntervalSince(recentLoaded.date) < 900 { return }
        await loadRecent()
    }

    private func loadRecent() async {
        guard let ref = model.referenceLocation else {
            recent = []
            return
        }
        let zone = model.locationKey
        do {
            let prices = try await OpenPricesAPI.recentPricesNear(lat: ref.coordinate.latitude,
                                                                  lon: ref.coordinate.longitude,
                                                                  radiusKm: model.settings.radiusKm)
            let observations = PriceEngine.observations(from: prices)
            recent = Array(PriceEngine.latestPerProduct(observations)
                .sorted { $0.date > $1.date }
                .prefix(30))
            recentLoaded = (zone, Date())
        } catch {
            // On garde l'affichage précédent en cas d'erreur réseau.
        }
    }
}

/// Un produit suivi : meilleur prix actuel autour de soi, baisse éventuelle, prix cible.
struct WatchRow: View {
    let item: WatchItem
    let currency: String

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: item.product.imageURL, size: 48, name: item.product.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.product.name).lineLimit(2)
                Text(item.bestStoreName.map { Fmt.join($0, item.bestDate.map { Fmt.day($0) }) } ?? "Pas encore de prix près de vous")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(item.bestPrice.map { Fmt.price($0, currency) } ?? "—")
                    .font(.headline.monospacedDigit())
                    .fixedSize()
                if item.hasNewDrop, let best = item.bestPrice, let previous = item.previousBestPrice {
                    Pill(text: "−\(Fmt.price(previous - best, currency))", tone: .good)
                } else if let target = item.targetPrice {
                    Text("visé \(Fmt.price(target, currency))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
        }
    }
}
