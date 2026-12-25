import SwiftUI

// MARK: - Grille des rayons

/// Les rayons du catalogue, en petites cartes (2 par ligne) : les plus courants, puis tous à la demande.
/// Des boutons (et non des liens) : plusieurs liens dans une même ligne de liste s'ouvriraient tous à la fois.
struct RayonGrid: View {
    let onSelect: (Rayon) -> Void
    @State private var showAll = false

    var body: some View {
        let shown = showAll ? Rayon.all : Array(Rayon.all.prefix(8))
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(shown) { rayon in
                    Button {
                        onSelect(rayon)
                    } label: {
                        RayonTile(rayon: rayon)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("rayon-\(rayon.tag)")
                }
            }
            if !showAll {
                Button("Tous les rayons") {
                    withAnimation(.snappy) { showAll = true }
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("allRayons")
            }
        }
    }
}

struct RayonTile: View {
    let rayon: Rayon

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: rayon.icon)
                .font(.body)
                .foregroundStyle(Color.brand)
                .frame(width: 26)
            Text(rayon.name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(Look.surface, in: .rect(cornerRadius: 18))
    }
}

// MARK: - Un rayon

/// Produits d'un rayon : tout le catalogue, ceux qui ont des prix, ou les moins chers au kilo.
struct RayonView: View {
    @Environment(AppModel.self) private var model
    let rayon: Rayon

    enum Mode: String, CaseIterable, Identifiable {
        case all = "Tous"
        case priced = "Avec prix"
        case cheapest = "Moins chers"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .all
    @State private var filter = ""

    // Catalogue complet
    @State private var items: [CatalogItem] = []
    @State private var total = 0
    @State private var page = 0
    @State private var hasMore = true
    // Produits avec des prix
    @State private var priced: [OPProduct] = []
    @State private var pricedPage = 0
    @State private var pricedHasMore = true
    // Moins chers au kilo
    @State private var cheapest: [CheaperAlternative] = []

    @State private var loading = false
    @State private var errorText: String? = nil
    /// Change à chaque rechargement : les réponses d'un chargement précédent sont ignorées.
    @State private var generation = 0

    private var reloadKey: String { mode.rawValue + "|" + filter.trimmed }

    var body: some View {
        List {
            Section {
                Picker("Affichage", selection: $mode) {
                    ForEach(Mode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .clearListRow(top: 0, bottom: 0)
            }

            Section {
                content
                if loading {
                    HStack(spacing: 10) {
                        Spinner()
                        Text("Chargement…").foregroundStyle(.secondary)
                    }
                }
                if let errorText {
                    TroubleLabel(text: errorText)
                    Button("Réessayer") { Task { await reload() } }
                }
            } header: {
                if mode == .all && total > 0 {
                    // Le service s'arrête de compter à 10 000.
                    Text(total == 1 ? "1 produit" : "\(total >= 10_000 ? "Plus de " : "")\(Fmt.count(total)) produits")
                } else if mode == .cheapest && !cheapest.isEmpty {
                    Text("Prix les plus bas au kilo ou au litre")
                }
            }
        }
        .startsAtTop()
        .navigationTitle(rayon.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: "Chercher dans \(rayon.name.lowercased())")
        .loads(for: reloadKey) {
            await reload()
            return errorText == nil
        }
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .all:
            // Sans porc si demandé ; le chargement de la suite part du dernier produit reçu, affiché ou non.
            let shown = items.filter { model.dietAllows($0.product) }
            if !loading && shown.isEmpty && errorText == nil {
                Text(items.isEmpty ? "Aucun produit trouvé." : "Aucun produit sans porc sur cette page.")
                    .foregroundStyle(.secondary)
            }
            ForEach(shown) { item in
                NavigationLink(value: item.product) {
                    CatalogRow(item: item)
                }
                .onAppear {
                    if item.id == shown.last?.id { Task { await loadMore() } }
                }
            }
            hiddenNote(items.count - shown.count)
        case .priced:
            let shown = priced.filter { model.dietAllows($0.asProduct()) }
            if !loading && shown.isEmpty && errorText == nil {
                Text("Aucun prix relevé pour ce rayon pour l'instant.").foregroundStyle(.secondary)
            }
            ForEach(shown, id: \.code) { product in
                NavigationLink(value: product.asProduct()) {
                    ProductRow(product: product.asProduct(),
                               subtitle: product.priceCount.map { "\($0) prix relevé\($0 > 1 ? "s" : "")" })
                }
                .onAppear {
                    if product.code == shown.last?.code { Task { await loadMore() } }
                }
            }
            hiddenNote(priced.count - shown.count)
        case .cheapest:
            let shown = cheapest.filter { model.dietAllows($0.obs.product) }
            if !loading && shown.isEmpty && errorText == nil {
                Text("Pas assez de prix au kilo dans ce rayon.").foregroundStyle(.secondary)
            }
            ForEach(shown) { alternative in
                NavigationLink(value: alternative.obs.product) {
                    AlternativeRow(alternative: alternative)
                }
            }
            hiddenNote(cheapest.count - shown.count)
        }
    }

    /// « 3 produits au porc masqués » (+ de quoi charger la suite si tout une page a été masquée).
    @ViewBuilder
    private func hiddenNote(_ hidden: Int) -> some View {
        if hidden > 0 {
            HStack {
                Text(hidden == 1 ? "1 produit au porc masqué" : "\(hidden) produits au porc masqués")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                if !loading && (mode == .all ? hasMore : (mode == .priced && pricedHasMore)) {
                    Button("Voir plus") { Task { await loadMore() } }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                }
            }
        }
    }

    // MARK: Chargement

    private func reload() async {
        if !filter.trimmed.isEmpty {
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
        }
        generation += 1
        items = []
        total = 0
        page = 0
        hasMore = true
        priced = []
        pricedPage = 0
        pricedHasMore = true
        cheapest = []
        errorText = nil
        loading = false
        if mode == .cheapest {
            await loadCheapest()
        } else {
            await loadMore()
        }
    }

    private func loadMore() async {
        guard !loading else { return }
        let text = filter.trimmed
        let current = generation
        loading = true
        defer {
            if current == generation { loading = false }
        }
        do {
            switch mode {
            case .all:
                guard hasMore else { return }
                let next = try await CatalogAPI.search(text: text, rayon: rayon, page: page + 1)
                guard current == generation else { return }
                let known = Set(items.map(\.id))
                items += next.items.filter { !known.contains($0.id) }
                total = next.total
                page = next.page
                hasMore = next.hasMore && !next.items.isEmpty
            case .priced:
                guard pricedHasMore else { return }
                let next = try await OpenPricesAPI.pricedProducts(category: rayon.tag, nameContains: text, page: pricedPage + 1)
                guard current == generation else { return }
                let known = Set(priced.map(\.code))
                priced += next.products.filter { !known.contains($0.code) }
                pricedPage += 1
                pricedHasMore = next.hasMore && !next.products.isEmpty
            case .cheapest:
                break
            }
        } catch {
            if !error.isCancellation {
                errorText = "Chargement impossible : \(error.localizedDescription)"
            }
        }
    }

    private func loadCheapest() async {
        let current = generation
        loading = true
        defer {
            if current == generation { loading = false }
        }
        do {
            let prices = try await OpenPricesAPI.categoryPrices(category: rayon.tag)
            guard current == generation else { return }
            var observations = PriceEngine.filter(PriceEngine.observations(from: prices),
                                                  country: model.country,
                                                  currency: model.settings.currency)
            let text = filter.trimmed
            if !text.isEmpty {
                observations = observations.filter { $0.productName.localizedStandardContains(text) }
            }
            // Unité la plus fréquente du rayon (kg ou L).
            let units = observations.compactMap { $0.unitAmount?.unit }
            let unit = units.filter { $0 == "L" }.count > units.count / 2 ? "L" : "kg"
            cheapest = Array(PriceEngine.cheaperAlternatives(observations: observations, excluding: "",
                                                            unit: unit, below: nil, limit: 40))
        } catch {
            if !error.isCancellation {
                errorText = "Chargement impossible : \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Lignes

/// Un produit du catalogue : photo, nom, marque, contenance, Nutri-Score.
struct CatalogRow: View {
    let item: CatalogItem

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: item.product.imageURL, size: 52, name: item.product.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.product.name).lineLimit(2)
                let details = Fmt.join(item.product.brand, item.product.quantity)
                if !details.isEmpty {
                    Text(details).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if let grade = item.nutriScore {
                NutriScoreTag(grade: grade)
            }
        }
    }
}
