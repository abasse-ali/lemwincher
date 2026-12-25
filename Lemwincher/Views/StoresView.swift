import SwiftUI
import MapKit

/// Écrans ouverts depuis « Autour de moi ».
enum StoresRoute: Hashable {
    case map, fuel, ranking, promotions
}

/// Onglet « Autour de moi » : carte, le moins cher, promos, enseignes et magasins proches.
struct StoresView: View {
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()
    /// Recherche de magasins (nom, enseigne, adresse), puis sur Plans pour ceux qui ne sont pas encore connus.
    @State private var searchText = ""
    @State private var planResults: [Store] = []
    @State private var planSearching = false
    @State private var showAllStores = false

    private var isSearching: Bool { !searchText.trimmed.isEmpty }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if model.referenceLocation == nil {
                    LocationNeededView()
                } else {
                    List {
                        if isSearching { searchSections } else { homeSections }
                    }
                    .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always),
                                prompt: "Rechercher un magasin")
                    .autocorrectionDisabled()
                    .refreshable { await reload() }
                }
            }
            .navigationTitle("Autour de moi")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsButton() }
            }
            .appDestinations()
            .navigationDestination(for: StoresRoute.self) { route in
                switch route {
                case .map: StoresMapView { path.append($0) }
                case .fuel: FuelView()
                case .ranking: ChainRankingView()
                case .promotions: PromotionsView()
                }
            }
        }
        .task(id: model.locationKey) {
            async let fuel: Void = model.refreshFuel()
            async let promos: Void = model.refreshPromos()
            await model.refreshStores()
            // Le pays, connu avec les magasins, décide des enseignes comparées.
            await model.refreshChainIndex()
            _ = await (fuel, promos)
        }
        .loads(for: searchText) {
            await searchPlans()
            return true
        }
    }

    /// Dans sa propre tâche : la liste redessinée pendant le chargement annulerait celle de « tirer pour rafraîchir ».
    private func reload() async {
        let model = model
        if !model.isUITest { model.locationManager.request() }
        await Task {
            async let stores: Void = model.refreshStores(force: true)
            async let fuel: Void = model.refreshFuel(force: true)
            async let promos: Void = model.refreshPromos(force: true)
            _ = await (stores, fuel, promos)
        }.value
    }

    /// Supermarchés trouvés par Plans pour la recherche (après une courte pause dans la frappe).
    private func searchPlans() async {
        let query = searchText.trimmed
        guard query.count >= 2 else {
            planResults = []
            planSearching = false
            return
        }
        try? await Task.sleep(for: .milliseconds(500))
        if Task.isCancelled { return }
        planSearching = true
        let found = await StoreSearch.apple(query: query, near: model.referenceLocation, excluding: model.knownStores)
        if Task.isCancelled { return }
        planResults = found
        planSearching = false
    }

    // MARK: Accueil

    @ViewBuilder
    private var homeSections: some View {
        if let release = UpdateWatch.shared.available {
            Section { UpdateCard(release: release).clearListRow(top: 0, bottom: 0) }
                .listSectionSpacing(14)
        }
        if let renewal = Renewal.current, renewal.urgency != .calm {
            Section { RenewalCard(renewal: renewal).clearListRow(top: 0, bottom: 0) }
                .listSectionSpacing(14)
        }
        Section {
            Button {
                path.append(StoresRoute.map)
            } label: {
                StoresMapCard()
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Carte des magasins")
            .accessibilityIdentifier("storesMap")
            .clearListRow(top: 0, bottom: 6)

            cheapestCards
                .clearListRow(top: 6, bottom: 0)
        }
        .listSectionSpacing(14)
        promoSection
        favoritesSection
        chainsSection
        storesSection
    }

    /// L'enseigne la moins chère près de chez vous, et le carburant le moins cher.
    private var cheapestCards: some View {
        let reference = model.referenceLocation
        let fuel = model.settings.fuelType
        let station = FuelStats.ranked(model.fuelStations, fuel: fuel).first
        let nearby = model.nearestStoreByChain
        let chain = model.chainIndex?.entries.first { nearby[$0.key] != nil }
        let store = chain.flatMap { nearby[$0.key] }

        return HStack(spacing: 12) {
            Button {
                if let store { path.append(store) } else { path.append(StoresRoute.ranking) }
            } label: {
                BestCard(title: "Enseigne la moins chère",
                         value: chain?.name ?? (model.chainIndexLoading ? "Calcul…" : "—"),
                         detail: chain.map { Fmt.join($0.differenceText, store?.distance(from: reference).map { Fmt.distance($0) }) }
                            ?? "Voir le classement")
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("bestChainTile")

            Button {
                path.append(StoresRoute.fuel)
            } label: {
                BestCard(title: "\(fuel.label) le moins cher",
                         value: (station?.price(for: fuel)?.value).map { Fmt.fuel($0) } ?? (model.fuelLoading ? "Calcul…" : "—"),
                         detail: station.map { station in
                             Fmt.join(station.title, reference.map { Fmt.distance(station.location.distance(from: $0)) })
                         } ?? "Voir les stations")
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("fuelLink")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Les plus fortes remises en carrousel ; le reste dans la liste complète.
    private var promoSection: some View {
        let deals = model.promoDeals
        return Section {
            if deals.isEmpty {
                NavigationLink(value: StoresRoute.promotions) {
                    LabeledContent("Promos", value: model.promosLoading ? "Recherche…" : "Aucune en ce moment")
                }
                .accessibilityIdentifier("allPromosLink")
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(deals.prefix(15)) { deal in
                            Button {
                                path.append(deal.product)
                            } label: {
                                PromoCard(deal: deal)
                            }
                            .buttonStyle(PressStyle())
                            .contextMenu { promoMenu(deal) }
                            .accessibilityIdentifier("promoCard")
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()
                .clearListRow(top: 0, bottom: 0)
            }
        } header: {
            if !deals.isEmpty {
                HStack {
                    Text("Promos")
                    Spacer()
                    Button("Tout voir") { path.append(StoresRoute.promotions) }
                        .font(.subheadline)
                        .accessibilityIdentifier("allPromosLink")
                }
            }
        }
    }

    @ViewBuilder
    private func promoMenu(_ deal: PromoDeal) -> some View {
        Button {
            model.addToList(deal.product)
        } label: {
            Label("Ajouter à ma liste", systemImage: "cart.badge.plus")
        }
        if let store = deal.observation.store {
            Button {
                path.append(model.knownStores.first { $0.id == store.id } ?? store)
            } label: {
                Label("Voir \(deal.storeName)", systemImage: "storefront")
            }
        }
    }

    @ViewBuilder
    private var favoritesSection: some View {
        let favorites = StoreSearch.byDistance(model.settings.favoriteStores, from: model.referenceLocation)
        if !favorites.isEmpty {
            Section("Mes magasins") {
                ForEach(favorites) { store in
                    NavigationLink(value: store) { row(store, favorite: false) }
                }
            }
        }
    }

    /// Les enseignes présentes autour de vous, de la moins chère à la plus chère.
    @ViewBuilder
    private var chainsSection: some View {
        let nearby = model.nearestStoreByChain
        if let report = model.chainIndex {
            let entries = report.entries.filter { nearby[$0.key] != nil }
            if !entries.isEmpty {
                Section("Enseignes les moins chères") {
                    ForEach(Array(entries.prefix(3).enumerated()), id: \.element.id) { index, entry in
                        if let store = nearby[entry.key] {
                            NavigationLink(value: store) {
                                ChainRankRow(rank: index + 1, entry: entry, store: store,
                                             distance: store.distance(from: model.referenceLocation))
                            }
                        }
                    }
                    NavigationLink("Classement complet", value: StoresRoute.ranking)
                        .accessibilityIdentifier("chainRankingLink")
                }
            }
        } else if let error = model.chainIndexError {
            Section {
                TroubleLabel(text: error)
                Button("Réessayer") { Task { await model.refreshChainIndex(force: true) } }
            }
        }
    }

    private var storesSection: some View {
        @Bindable var bindable = model
        let settings = $bindable.state.settings
        let visible = model.visibleStores
        let shown = showAllStores ? visible : Array(visible.prefix(12))
        return Section {
            if model.storesLoading && model.stores.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Recherche des magasins…").foregroundStyle(.secondary)
                }
            }
            if let error = model.storesError {
                TroubleLabel(text: error)
            } else if visible.isEmpty && !model.stores.isEmpty {
                Text(model.settings.openNowOnly ? "Aucun magasin ouvert en ce moment." : "Aucun magasin de ce type à proximité.")
                    .foregroundStyle(.secondary)
            }
            ForEach(shown) { store in
                NavigationLink(value: store) { row(store, favorite: model.isFavorite(store)) }
                    .accessibilityIdentifier("storeRow")
            }
            if shown.count < visible.count {
                Button("Voir les \(Fmt.count(visible.count)) magasins") {
                    withAnimation(.snappy) { showAllStores = true }
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 10) {
                Text("À moins de \(Int(model.settings.radiusKm)) km")
                HStack(spacing: 8) {
                    Chip(title: "Ouverts maintenant", selected: settings.openNowOnly.wrappedValue) {
                        settings.openNowOnly.wrappedValue.toggle()
                    }
                    .accessibilityIdentifier("openNowToggle")
                    Chip(title: "Petits commerces", selected: !settings.supermarketsOnly.wrappedValue) {
                        settings.supermarketsOnly.wrappedValue.toggle()
                    }
                }
                .padding(.bottom, 4)
            }
        } footer: {
            let hidden = model.storesWithUnknownHours
            if hidden > 0 {
                Text(hidden == 1 ? "1 magasin aux horaires inconnus est masqué."
                                 : "\(hidden) magasins aux horaires inconnus sont masqués.")
            } else if let source = model.storesSource {
                Text("Source : \(source).")
            }
        }
    }

    private func row(_ store: Store, favorite: Bool) -> some View {
        StoreRow(store: store,
                 distance: store.distance(from: model.referenceLocation),
                 chainEntry: model.chainIndex?.entry(for: store.chainKey),
                 favorite: favorite)
    }

    // MARK: Recherche

    /// Magasins connus (nom, enseigne, adresse), puis ceux trouvés sur Plans.
    @ViewBuilder
    private var searchSections: some View {
        let matches = StoreSearch.matches(model.knownStores, query: searchText, reference: model.referenceLocation)
        if !matches.isEmpty {
            Section("Autour de moi") {
                ForEach(matches.prefix(40)) { store in
                    NavigationLink(value: store) { row(store, favorite: model.isFavorite(store)) }
                        .accessibilityIdentifier("storeSearchResult")
                }
            }
        }
        if planSearching || !planResults.isEmpty {
            Section("Plus loin, d'après Plans") {
                if planResults.isEmpty { ProgressView() }
                ForEach(planResults) { store in
                    NavigationLink(value: store) { row(store, favorite: model.isFavorite(store)) }
                }
            }
        }
        if matches.isEmpty && planResults.isEmpty && !planSearching {
            ContentUnavailableView.search(text: searchText)
                .listRowBackground(Color.clear)
        }
    }
}

/// « Gazole le moins cher », « 1,990 € », « Station Toulouse · 3,7 km ».
struct BestCard: View {
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// Une ligne du classement des enseignes.
struct ChainRankRow: View {
    let rank: Int
    let entry: ChainIndexEntry
    let store: Store?
    let distance: Double?

    var body: some View {
        HStack(spacing: 12) {
            RankDisc(rank: rank, best: rank == 1)
            StoreLogo(url: store?.displayLogoURL ?? Chain.logoURL(brand: entry.name), size: 36,
                      chainKey: store?.chainKey ?? entry.key)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.headline).lineLimit(1)
                Text(store.map { Fmt.join(distance.map { Fmt.distance($0) }, $0.name == entry.name ? nil : $0.name) }
                     ?? "Pas dans votre zone")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            ChainIndexBadge(entry: entry)
        }
    }
}

/// Classement complet des enseignes du pays.
struct ChainRankingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let nearby = model.nearestStoreByChain
        List {
            if let report = model.chainIndex {
                Section {
                    ForEach(Array(report.entries.enumerated()), id: \.element.id) { index, entry in
                        if let store = nearby[entry.key] {
                            NavigationLink(value: store) {
                                ChainRankRow(rank: index + 1, entry: entry, store: store,
                                             distance: store.distance(from: model.referenceLocation))
                            }
                        } else {
                            ChainRankRow(rank: index + 1, entry: entry, store: nil, distance: nil)
                        }
                    }
                } footer: {
                    Text("Écart avec le prix moyen, sur \(report.productCount) produits de grandes marques relevés en France depuis 12 mois (Open Prices), hors promos. Calculé le \(Signature.date(report.date)).")
                }
                Section {
                    Link("Carte des supermarchés de l'UFC-Que Choisir",
                         destination: URL(string: "https://www.quechoisir.org/carte-interactive-drives-n21243/")!)
                }
            }
        }
        .startsAtTop()
        .overlay {
            if model.chainIndex == nil {
                if model.chainIndexLoading {
                    ContentUnavailableView {
                        ProgressView()
                    } description: {
                        Text("Calcul du classement…")
                    }
                } else {
                    ContentUnavailableView {
                        Label("Classement indisponible", systemImage: "list.number")
                    } description: {
                        Text(model.chainIndexError ?? "Il n'a pas encore été calculé.")
                    } actions: {
                        Button("Calculer") { Task { await model.refreshChainIndex(force: true) } }
                    }
                }
            }
        }
        .navigationTitle("Classement des enseignes")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refreshChainIndex(force: true) }
    }
}
