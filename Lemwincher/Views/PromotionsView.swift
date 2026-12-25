import SwiftUI

/// Prix promo, et prix habituel barré quand il est connu.
struct PromoPriceView: View {
    let deal: PromoDeal

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(Fmt.price(deal.price, deal.currency))
                .font(.headline.monospacedDigit())
                .foregroundStyle(Color.primary)
            if let regular = deal.regularPrice, regular > deal.price + 0.005 {
                Text(Fmt.price(regular, deal.currency))
                    .font(.footnote.monospacedDigit())
                    .strikethrough()
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// Carte d'une promo dans le carrousel de l'accueil.
struct PromoCard: View {
    let deal: PromoDeal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProductThumb(url: deal.product.imageURL, size: 92, name: deal.product.name)
                .frame(maxWidth: .infinity)
            PromoBadge(percent: deal.discountPercent)
            VStack(alignment: .leading, spacing: 2) {
                Text(deal.product.name)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                PromoPriceView(deal: deal)
                Text(deal.storeName)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(width: 164, alignment: .leading)
        .background(Look.surface, in: .rect(cornerRadius: Look.corner))
        .accessibilityElement(children: .combine)
    }
}

/// Ligne d'une promo dans la liste complète.
struct PromoRow: View {
    let deal: PromoDeal
    var showStore = true

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: deal.product.imageURL, size: 52, name: deal.product.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(deal.product.name)
                    .lineLimit(2)
                let details = Fmt.join(deal.product.brand, deal.product.quantity)
                if !details.isEmpty {
                    Text(details).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(Fmt.join(showStore ? deal.storeName : nil,
                              showStore ? deal.distance.map { Fmt.distance($0) } : nil,
                              Fmt.day(deal.date),
                              deal.isMine ? "votre relevé" : nil))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                PromoPriceView(deal: deal)
                PromoBadge(percent: deal.discountPercent)
            }
        }
    }
}

/// Toutes les promos relevées autour de soi, par magasin ou par remise.
struct PromotionsView: View {
    enum Order: String, CaseIterable, Identifiable {
        case byStore = "Par magasin"
        case byDiscount = "Par remise"
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var order: Order = .byStore

    /// Les promos dont le produit, la marque ou le magasin contient le texte cherché.
    private var deals: [PromoDeal] {
        let needle = SuggestionEngine.normalize(query.trimmed)
        guard !needle.isEmpty else { return model.promoDeals }
        return model.promoDeals.filter { deal in
            SuggestionEngine.normalize([deal.product.name, deal.product.brand ?? "", deal.storeName].joined(separator: " "))
                .contains(needle)
        }
    }

    private struct StoreGroup: Identifiable {
        let id: String
        let name: String
        let distance: Double?
        let deals: [PromoDeal]
    }

    /// Magasins du plus proche au plus loin, chacun avec ses promos (plus fortes remises d'abord).
    private func groups(_ deals: [PromoDeal]) -> [StoreGroup] {
        Dictionary(grouping: deals) { $0.observation.storeKey }
            .map { key, list in StoreGroup(id: key, name: list[0].storeName, distance: list[0].distance, deals: list) }
            .sorted { a, b in
                let da = a.distance ?? .infinity, db = b.distance ?? .infinity
                return da != db ? da < db : a.name < b.name
            }
    }

    var body: some View {
        let deals = self.deals
        List {
            if !deals.isEmpty {
                Section {
                    Picker("Ordre", selection: $order) {
                        ForEach(Order.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .clearListRow(top: 0, bottom: 0)
                }
                if order == .byDiscount {
                    Section {
                        ForEach(deals) { row($0, showStore: true) }
                    }
                } else {
                    ForEach(groups(deals)) { group in
                        Section(Fmt.join(group.name, group.distance.map { Fmt.distance($0) })) {
                            ForEach(group.deals) { row($0, showStore: false) }
                        }
                    }
                }
                Section {} footer: {
                    Text("Promos des 14 derniers jours, lues sur les sites que vous suivez ou partagées sur Open Prices.")
                }
            }
        }
        .overlay {
            if deals.isEmpty {
                if model.promosLoading {
                    ProgressView()
                } else if query.trimmed.isEmpty {
                    ContentUnavailableView("Aucune promo en ce moment", systemImage: "tag",
                                           description: Text("Ouvrez le site d'un magasin et touchez « Lire les prix » : ses promos s'afficheront ici."))
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .startsAtTop()
        .navigationTitle("Promos")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Produit, marque ou magasin")
        .refreshable { await model.refreshPromos(force: true) }
        .task { await model.refreshPromos() }
    }

    private func row(_ deal: PromoDeal, showStore: Bool) -> some View {
        NavigationLink(value: deal.product) {
            PromoRow(deal: deal, showStore: showStore)
        }
        .swipeActions(edge: .trailing) {
            Button {
                model.addToList(deal.product)
            } label: {
                Label("Ma liste", systemImage: "cart.badge.plus")
            }
            .tint(Color.brandFill)
        }
        .accessibilityIdentifier("promoRow")
    }
}
