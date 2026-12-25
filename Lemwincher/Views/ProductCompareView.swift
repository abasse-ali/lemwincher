import SwiftUI
import Charts

/// Fiche d'un produit : où le trouver et à quel prix, les enseignes, l'évolution de son prix,
/// les produits semblables moins chers au kilo, puis sa composition.
struct ProductCompareView: View {
    @Environment(AppModel.self) private var model

    @State private var product: Product
    @State private var local: [PriceObservation] = []
    @State private var national: [PriceObservation] = []
    @State private var loading = false
    @State private var trouble: String? = nil
    @State private var didLookup = false
    @State private var facts: ProductFacts? = nil
    @State private var alternatives: [CheaperAlternative]? = nil
    @State private var alternativesLoading = false
    @State private var showOtherChains = false
    @State private var showAddPrice = false
    @State private var showDriveCapture = false
    @State private var askTarget = false
    @State private var targetText = ""

    init(product: Product) {
        _product = State(initialValue: product)
    }

    // MARK: Données dérivées

    /// Les magasins du rayon seulement (meilleur prix, économie, suivi du prix).
    private func withinRadius(_ rows: [PriceObservation]) -> [PriceObservation] {
        let reference = model.referenceLocation
        let radius = model.radiusMeters
        return rows.filter { obs in
            guard let distance = obs.distance(from: reference) else { return true }
            return distance <= radius
        }
    }

    /// Rien autour de soi : les magasins les plus proches où le produit a été relevé en France (12 mois).
    private func elsewhere(_ usable: [PriceObservation], excluding rows: [PriceObservation]) -> [PriceObservation] {
        let reference = model.referenceLocation
        let known = Set(rows.map(\.storeKey))
        return Array(PriceEngine.latestPerStore(usable)
            .filter { !known.contains($0.storeKey) && $0.lat != nil }
            .sorted { ($0.distance(from: reference) ?? .infinity) < ($1.distance(from: reference) ?? .infinity) }
            .prefix(5))
    }

    /// Prix de référence au kilo / litre (médiane des enseignes, sinon le moins cher autour).
    private func referenceUnitPrice(estimates: [ChainEstimate], rows: [PriceObservation]) -> Double? {
        guard let amount = product.normalizedAmount else { return nil }
        if !estimates.isEmpty {
            return amount.unitPrice(ChainStats.median(estimates.map(\.median)))
        }
        return rows.first.map { amount.unitPrice($0.price) }
    }

    // MARK: Vue

    var body: some View {
        let mine = model.myObservations(productCode: product.code)
        // Dernier prix connu dans chaque magasin du rayon, et dans ceux de mes relevés même plus loin
        // (un drive choisi sur le site d'une enseigne).
        let allRows = PriceEngine.latestPerStore(local + mine).sorted { $0.price < $1.price }
        let rows = withinRadius(allRows)
        let usable = PriceEngine.filter(national, country: model.country, currency: model.settings.currency)
        let farther = rows.isEmpty ? elsewhere(usable, excluding: allRows) : []
        let estimates = ChainStats.estimates(from: usable, near: model.referenceLocation)
        let nearby = model.nearestStoreByChain
        let nearbyEstimates = estimates.filter { nearby[$0.key] != nil }
        let otherEstimates = estimates.filter { nearby[$0.key] == nil }

        List {
            Section {
                VStack(spacing: 12) {
                    header(rows: rows, closest: allRows.first ?? farther.first)
                    actions(best: rows.first)
                }
                .clearListRow(top: 0, bottom: 0)
            }
            .listSectionSpacing(14)

            // Rappel en cours, porc, gélatine, additifs, promos relevées.
            ProductAlertsSection(product: product, facts: facts, observations: local + mine)

            targetSection
            localSection(rows: allRows, nearRows: rows, farther: farther)

            if !product.isCustom {
                estimatesSection(near: nearbyEstimates, others: otherEstimates, stores: nearby)
                historySection(usable + local + mine)
            }

            similarSection(reference: referenceUnitPrice(estimates: estimates, rows: rows))

            if let facts {
                Section("Composition") {
                    if let generic = facts.genericName {
                        Text(generic)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ProductFactsView(facts: facts)
                }
                if facts.hasDescription {
                    ProductDescriptionSection(facts: facts)
                }
            }
        }
        .startsAtTop()
        .navigationTitle("Comparatif")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareText(rows: rows, estimates: nearbyEstimates)) {
                    Label("Partager", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(isPresented: $showAddPrice) {
            AddPriceView(product: product)
        }
        .sheet(isPresented: $showDriveCapture) {
            DriveCaptureView(query: [product.name, product.brand].compactMap { $0 }.joined(separator: " "),
                             preferredChain: DriveSite.nearest(in: model.storesByDistance())?.chainPrefix)
        }
        .alert("Prix visé", isPresented: $askTarget) {
            TextField("Ex. : 3,50", text: $targetText)
                .keyboardType(.decimalPad)
            Button("Enregistrer") {
                let value = Double(targetText.replacingOccurrences(of: ",", with: ".").trimmed)
                model.setTargetPrice(value.flatMap { $0 > 0 ? $0 : nil }, for: product.code)
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Vous serez prévenu quand il sera à ce prix ou moins près de vous.")
        }
        .loads(for: model.locationKey) {
            await load()
            return trouble == nil
        }
        .refreshable { await Task { await load() }.value }
        .onAppear { model.markWatchSeen(product.code) }
    }

    // MARK: En-tête

    /// Photo, nom, et le prix qui compte : le moins cher près de vous, sinon le plus proche où il a été vu.
    private func header(rows: [PriceObservation], closest: PriceObservation?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                ProductThumb(url: product.imageURL, size: 104, name: product.name)
                VStack(alignment: .leading, spacing: 4) {
                    Text(product.name)
                        .font(.title3.bold())
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                    let details = Fmt.join(product.brand, product.quantity)
                    if !details.isEmpty {
                        Text(details)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if !product.isCustom {
                        Text(product.code)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Code-barres \(product.code)")
                    }
                }
            }

            Divider()

            if let shown = rows.first ?? closest {
                HStack(spacing: 12) {
                    Text(Fmt.price(shown.price, shown.currency))
                        .font(.title.bold())
                        .foregroundStyle(rows.count > 1 ? Color.brand : Color.primary)
                        .fixedSize()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(rows.isEmpty ? "Vu au plus près chez" : rows.count > 1 ? "Le moins cher près de vous" : "Relevé près de vous")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(Fmt.join(shown.storeName, shown.distance(from: model.referenceLocation).map { Fmt.distance($0) }))
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
            } else if loading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Recherche des prix…")
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            } else {
                Text("Pas encore de prix près de vous")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let reassurance {
                InlineLabel(reassurance, systemImage: "checkmark.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }

    /// Ce qui a été vérifié et va bien : « Aucun rappel en cours · Sans viande ».
    private var reassurance: String? {
        guard !product.isCustom, model.recall(for: product.code) == nil else { return nil }
        let meatless = model.settings.noPork && facts?.isVegetarian == true && facts?.containsPork != true
        return Fmt.join(model.recallChecked(product.code) ? "Aucun rappel en cours" : nil,
                        meatless ? "Sans viande" : nil).nilIfBlank
    }

    private func actions(best: PriceObservation?) -> some View {
        let inList = model.isInList(product)
        let watched = model.isWatched(product)
        return VStack(spacing: 12) {
            Button {
                model.addToList(product)
            } label: {
                WideLabel(title: inList ? "Dans ma liste" : "Ajouter à ma liste",
                          systemImage: inList ? "checkmark" : "cart.badge.plus")
            }
            .primaryButton()
            .disabled(inList)

            HStack(spacing: 10) {
                Button {
                    showAddPrice = true
                } label: {
                    ActionTileLabel(title: "Noter un prix", systemImage: "tag")
                }
                Button {
                    model.toggleWatch(product, currentBest: best)
                } label: {
                    ActionTileLabel(title: watched ? "Prix suivi" : "Suivre le prix", systemImage: watched ? "bell.fill" : "bell")
                }
                .accessibilityLabel(watched ? "Ne plus suivre le prix" : "Suivre le prix")
                Button {
                    showDriveCapture = true
                } label: {
                    ActionTileLabel(title: "Prix en ligne", systemImage: "safari")
                }
                .accessibilityIdentifier("driveCaptureButton")
            }
            .buttonStyle(PressStyle())
        }
    }

    /// Prix suivi : le prix à partir duquel être prévenu.
    @ViewBuilder
    private var targetSection: some View {
        if let item = model.state.watchlist.first(where: { $0.id == product.code }) {
            Section {
                Button {
                    targetText = item.targetPrice.map { Fmt.amount($0) } ?? ""
                    askTarget = true
                } label: {
                    LabeledContent {
                        Text(item.targetPrice.map { Fmt.price($0, model.settings.currency) } ?? "Choisir")
                            .foregroundStyle(Color.brand)
                    } label: {
                        Text("Prix visé")
                            .foregroundStyle(Color.primary)
                    }
                }
            } footer: {
                Text("Une notification vous prévient quand son prix baisse près de vous.")
            }
        }
    }

    // MARK: Où le trouver

    private func localSection(rows: [PriceObservation], nearRows: [PriceObservation], farther: [PriceObservation]) -> some View {
        Section {
            if model.referenceLocation == nil {
                Text("Activez la localisation ou indiquez votre adresse dans les réglages pour comparer les prix près de vous.")
                    .foregroundStyle(.secondary)
            }
            if loading && rows.isEmpty && farther.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Recherche des prix…").foregroundStyle(.secondary)
                }
            }
            if let trouble {
                TroubleLabel(text: trouble)
            } else if !loading && rows.isEmpty && model.referenceLocation != nil {
                Text(farther.isEmpty
                     ? "Personne n'a encore relevé son prix à moins de \(Int(model.settings.radiusKm)) km. Notez-le en magasin : il servira à comparer."
                     : "Pas encore relevé à moins de \(Int(model.settings.radiusKm)) km. Les magasins les plus proches où il a été vu :")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, obs in
                storeRow(obs, rank: index + 1, cheapest: index == 0 && rows.count > 1)
            }
            ForEach(Array(farther.enumerated()), id: \.element.id) { index, obs in
                storeRow(obs, rank: rows.count + index + 1, cheapest: false)
            }
        } header: {
            Text("Où le trouver")
        } footer: {
            if let cheapest = nearRows.first, let dearest = nearRows.last, dearest.price > cheapest.price {
                Text("\(Fmt.price(dearest.price - cheapest.price, cheapest.currency)) d'écart d'un magasin à l'autre. Prix d'Open Prices et de vos relevés.")
            } else if !rows.isEmpty {
                Text("Prix d'Open Prices et de vos relevés.")
            } else if !farther.isEmpty {
                Text("Relevés Open Prices des 12 derniers mois.")
            }
        }
    }

    @ViewBuilder
    private func storeRow(_ obs: PriceObservation, rank: Int, cheapest: Bool) -> some View {
        let row = CompareRow(obs: obs, rank: rank,
                             distance: obs.distance(from: model.referenceLocation),
                             cheapest: cheapest,
                             favorite: model.state.settings.favoriteStores.contains { $0.id == obs.storeKey })
        // La fiche du magasin connu (horaires, site…) plutôt qu'une copie faite depuis le relevé.
        if let store = model.knownStores.first(where: { $0.id == obs.storeKey }) ?? obs.store {
            NavigationLink(value: store) { row }
                .accessibilityIdentifier("whereToFindRow")
        } else {
            row
        }
    }

    // MARK: Enseignes et évolution

    @ViewBuilder
    private func estimatesSection(near: [ChainEstimate], others: [ChainEstimate], stores: [String: Store]) -> some View {
        if !near.isEmpty || !others.isEmpty {
            Section {
                ForEach(Array(near.enumerated()), id: \.element.id) { index, estimate in
                    let store = stores[estimate.key]
                    let row = ChainEstimateRow(estimate: estimate,
                                               nearestStore: store,
                                               distance: store?.distance(from: model.referenceLocation),
                                               cheapest: index == 0 && near.count > 1)
                    if let store {
                        NavigationLink(value: store) { row }
                    } else {
                        row
                    }
                }
                if !others.isEmpty {
                    DisclosureGroup(near.isEmpty ? "Enseignes en France (\(others.count))" : "Ailleurs en France (\(others.count))",
                                    isExpanded: $showOtherChains) {
                        ForEach(others) { estimate in
                            ChainEstimateRow(estimate: estimate, nearestStore: nil, distance: nil, cheapest: false)
                        }
                    }
                }
            } header: {
                Text("Prix par enseigne")
            } footer: {
                Text("Un vrai prix relevé à cette date dans l'un des magasins de l'enseigne, hors promotion. Il peut varier d'un magasin à l'autre.")
            }
        }
    }

    /// Prix relevés depuis 12 mois, dans la devise de l'utilisateur.
    @ViewBuilder
    private func historySection(_ observations: [PriceObservation]) -> some View {
        let limit = Calendar.current.date(byAdding: .month, value: -12, to: Date()) ?? .distantPast
        let points = Dictionary(observations.filter { $0.date >= limit && $0.currency == model.settings.currency }.map { ($0.id, $0) },
                                uniquingKeysWith: { first, _ in first })
            .values.sorted { $0.date < $1.date }
        if points.count >= 3 {
            Section("Évolution du prix") {
                PriceHistoryChart(observations: points)
                    .padding(.vertical, 6)
            }
        }
    }

    // MARK: Produits semblables

    @ViewBuilder
    private func similarSection(reference: Double?) -> some View {
        let similar = ValueCompare.genericQuery(for: product.name)
        let amount = product.normalizedAmount
        let canSearch = !product.isCustom && amount != nil && !(product.categories ?? []).isEmpty
        let unit = amount?.unit == "L" ? "litre" : "kilo"
        if !similar.isEmpty || canSearch {
            Section {
                if !similar.isEmpty {
                    NavigationLink(value: ValueCompareRoute(query: similar)) {
                        Label("Comparer tous les « \(similar) »", systemImage: "scalemass")
                    }
                    .accessibilityIdentifier("compareSimilar")
                }
                if canSearch {
                    if let alternatives {
                        if alternatives.isEmpty {
                            Text("Aucun produit semblable moins cher au \(unit) pour l'instant.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(alternatives) { alternative in
                            NavigationLink(value: alternative.obs.product) {
                                AlternativeRow(alternative: alternative)
                            }
                        }
                    } else if alternativesLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Recherche de produits semblables…").foregroundStyle(.secondary)
                        }
                    } else {
                        Button {
                            Task { await findAlternatives(below: reference) }
                        } label: {
                            Label("Trouver moins cher au \(unit)", systemImage: "arrow.down.right.circle")
                        }
                    }
                }
            } header: {
                Text("Produits semblables")
            } footer: {
                if canSearch, let reference {
                    Text("Celui-ci revient à environ \(Fmt.price(reference, model.settings.currency)) le \(unit).")
                }
            }
        }
    }

    /// Texte partagé : les prix du produit autour de soi.
    private func shareText(rows: [PriceObservation], estimates: [ChainEstimate]) -> String {
        var lines = [Fmt.join(product.name, product.brand, product.quantity)]
        let known = rows.isEmpty ? estimates.compactMap(\.reference) : rows
        if known.isEmpty {
            lines.append("Pas encore de prix relevé près de chez moi.")
        }
        for obs in known.prefix(6) {
            lines.append("• \(Fmt.price(obs.price, obs.currency)) chez \(obs.storeName) (\(Fmt.day(obs.date)))")
        }
        lines.append("Comparé avec Lemwincher")
        return lines.joined(separator: "\n")
    }

    // MARK: Chargement

    private enum Part {
        case details(Product?)
        case local([OPPrice]?)
        case national([OPPrice]?)
        case facts(ProductFacts?)
    }

    /// Tout est demandé en même temps ; chaque partie s'affiche dès qu'elle arrive.
    private func load() async {
        model.remember(product)
        guard !product.isCustom else { return }

        let code = product.code
        let latitude = model.referenceLocation?.coordinate.latitude
        let longitude = model.referenceLocation?.coordinate.longitude
        let radius = model.settings.radiusKm
        let needsDetails = !didLookup
            && (!product.hasDetails || product.imageURL == nil || product.categories == nil || product.unitQuantity == nil)
        let needsFacts = facts == nil
        didLookup = true
        loading = true
        trouble = nil
        async let recalls: Void = model.checkRecalls(for: [code])

        var pending = latitude == nil ? 1 : 2
        var failures = 0
        await withTaskGroup(of: Part.self) { group in
            if needsDetails {
                group.addTask { .details(await ProductLookup.lookup(code: code)) }
            }
            if let latitude, let longitude {
                group.addTask {
                    .local(try? await OpenPricesAPI.pricesNear(productCode: code, lat: latitude, lon: longitude, radiusKm: radius))
                }
            }
            group.addTask { .national(try? await OpenPricesAPI.nationalPrices(productCode: code)) }
            if needsFacts {
                group.addTask { .facts(try? await OpenFoodFactsAPI.facts(code: code)) }
            }
            for await part in group {
                if Task.isCancelled { return }
                switch part {
                case .details(let found):
                    if let found { complete(with: found) }
                case .local(let prices):
                    if let prices { local = PriceEngine.observations(from: prices) } else { failures += 1 }
                    pending -= 1
                case .national(let prices):
                    if let prices { national = PriceEngine.observations(from: prices) } else { failures += 1 }
                    pending -= 1
                case .facts(let found):
                    facts = found
                }
                if pending == 0 { loading = false }
            }
        }
        await recalls
        if Task.isCancelled { return }
        loading = false
        if failures == (latitude == nil ? 1 : 2) {
            trouble = "Prix de la communauté indisponibles. Vérifiez votre connexion internet."
        }
    }

    /// Complète un produit scanné ou venu d'une liste (nom, photo, contenance), sans rien écraser.
    private func complete(with found: Product) {
        if !product.hasDetails { product.name = found.name }
        product.brand = product.brand ?? found.brand
        product.quantity = product.quantity ?? found.quantity
        product.imageURL = product.imageURL ?? found.imageURL
        product.unitQuantity = product.unitQuantity ?? found.unitQuantity
        product.unitName = product.unitName ?? found.unitName
        product.categories = product.categories ?? found.categories
        model.remember(product)
    }

    /// Produits de la même catégorie moins chers au kilo, de la catégorie la plus précise à la plus large.
    private func findAlternatives(below reference: Double?) async {
        guard let amount = product.normalizedAmount, let categories = product.categories else {
            alternatives = []
            return
        }
        alternativesLoading = true
        defer { alternativesLoading = false }
        let candidates = Array(categories.filter { $0.hasPrefix("en:") }.reversed().prefix(3))
        var pricesByCategory: [Int: [OPPrice]] = [:]
        await withTaskGroup(of: (Int, [OPPrice]).self) { group in
            for (index, category) in candidates.enumerated() {
                group.addTask { (index, (try? await OpenPricesAPI.categoryPrices(category: category)) ?? []) }
            }
            for await (index, prices) in group { pricesByCategory[index] = prices }
        }
        let lists = candidates.indices.map { index in
            let observations = PriceEngine.filter(PriceEngine.observations(from: pricesByCategory[index] ?? []),
                                                  country: model.country,
                                                  currency: model.settings.currency)
                .filter { model.dietAllows($0.product) }
            return PriceEngine.cheaperAlternatives(observations: observations, excluding: product.code,
                                                   unit: amount.unit, below: reference)
        }
        alternatives = lists.first { $0.count >= 3 } ?? lists.max { $0.count < $1.count } ?? []
    }
}

// MARK: - Graphique

/// Prix relevés (points gris) et le plus bas de chaque mois (ligne verte) ; le doigt donne le détail d'un relevé.
struct PriceHistoryChart: View {
    let observations: [PriceObservation]
    @State private var touched: Date? = nil

    var body: some View {
        let lowest = PriceEngine.monthlyLowest(observations)
        let selected = touched.flatMap { date in
            observations.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        VStack(alignment: .leading, spacing: 14) {
            caption(selected)
            Chart {
                ForEach(observations) { obs in
                    PointMark(x: .value("Date", obs.date), y: .value("Prix", obs.price))
                        .symbolSize(44)
                        .foregroundStyle(Color.secondary.opacity(0.4))
                }
                ForEach(lowest) { obs in
                    LineMark(x: .value("Date", obs.date), y: .value("Prix", obs.price))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Color.brand)
                    PointMark(x: .value("Date", obs.date), y: .value("Prix", obs.price))
                        .symbolSize(44)
                        .foregroundStyle(Color.brand)
                }
                if let selected {
                    RuleMark(x: .value("Date", selected.date))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .foregroundStyle(Color.secondary.opacity(0.5))
                    PointMark(x: .value("Date", selected.date), y: .value("Prix", selected.price))
                        .symbolSize(110)
                        .foregroundStyle(Color.brand)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated).locale(Fmt.french))
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let price = value.as(Double.self) {
                            Text(Fmt.price(price, currency))
                        }
                    }
                }
            }
            .chartXSelection(value: $touched)
            .frame(height: 180)
            .accessibilityLabel("Évolution du prix sur 12 mois")

            if lowest.count > 1 {
                HStack(spacing: 16) {
                    HStack(spacing: 6) {
                        Circle().fill(Color.secondary.opacity(0.4)).frame(width: 8, height: 8)
                        Text("Prix relevé")
                    }
                    HStack(spacing: 6) {
                        Capsule().fill(Color.brand).frame(width: 16, height: 2)
                        Text("Le plus bas du mois")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
        }
    }

    private var currency: String { observations.first?.currency ?? "EUR" }

    /// L'étendue des prix ; sous le doigt, le relevé le plus proche.
    private func caption(_ selected: PriceObservation?) -> some View {
        let prices = observations.map(\.price)
        let lowest = Fmt.price(prices.min() ?? 0, currency)
        let highest = Fmt.price(prices.max() ?? 0, currency)
        return VStack(alignment: .leading, spacing: 2) {
            Text(selected.map { Fmt.price($0.price, $0.currency) } ?? (lowest == highest ? lowest : "\(lowest) à \(highest)"))
                .font(.title3.weight(.semibold))
            Text(selected.map { Fmt.join($0.storeName, Fmt.day($0.date)) } ?? "\(observations.count) prix relevés en 12 mois")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// Un produit semblable moins cher au kilo ou au litre.
struct AlternativeRow: View {
    let alternative: CheaperAlternative

    var body: some View {
        let obs = alternative.obs
        HStack(spacing: 12) {
            ProductThumb(url: obs.imageURL, size: 48, name: obs.productName)
            VStack(alignment: .leading, spacing: 2) {
                Text(obs.productName).lineLimit(2)
                Text(Fmt.join(obs.brand, obs.quantity, obs.chainName ?? obs.storeName))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Fmt.price(alternative.unitPrice, obs.currency))/\(alternative.unit)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Color.brand)
                    .fixedSize()
                Text(Fmt.price(obs.price, obs.currency))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
    }
}
