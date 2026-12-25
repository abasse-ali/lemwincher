import SwiftUI

/// Ouvre « Comparer » (onglet Produits, fiche d'un produit) ; `query` : produits similaires cherchés au départ.
struct ValueCompareRoute: Hashable {
    var query: String = ""
}

/// Comparer le rapport quantité/prix de produits similaires : au kilo, au litre ou à la pièce
/// (« 10 steaks hachés » à 7,99 € ou « 2 steaks hachés » à 3,99 € ?).
struct ValueCompareView: View {
    @Environment(AppModel.self) private var model
    @State private var draft: String
    @State private var query: String
    /// Unité choisie par l'utilisateur (sinon : au kilo, ou à la pièce si le poids manque).
    @State private var chosenBasis: ValueBasis?
    @State private var showEditor = false
    @State private var pendingEntry: ManualCompareEntry?

    init(initialQuery: String = "") {
        _draft = State(initialValue: initialQuery)
        _query = State(initialValue: initialQuery.trimmed)
    }

    private var manualItems: [ValueItem] { model.state.compareEntries.map(\.item) }

    /// Produits similaires dont le prix est connu : vos relevés, les rayons des sites, Open Prices.
    private var foundItems: [ValueItem] {
        guard !query.isEmpty else { return [] }
        let results = model.suggestionResults(for: query)
        return SuggestionEngine.merge(personal: model.personalSuggestions(for: query), remote: results.items)
            .filter { model.dietAllows($0.product) }
            .compactMap { suggestion in
                guard let offer = suggestion.offer else { return nil }
                return ValueItem(id: suggestion.id, product: suggestion.product, price: offer.price,
                                 currency: offer.currency, place: offer.place)
            }
    }

    var body: some View {
        let items = manualItems + foundItems
        let available = ValueCompare.availableBases(items)
        let basis = chosenBasis.flatMap { available.contains($0) ? $0 : nil } ?? ValueCompare.defaultBasis(items)
        let results = model.suggestionResults(for: query)
        let loading = !query.isEmpty && results.pricing

        List {
            searchSection(loading: loading)

            if let basis, available.count > 1 {
                Section {
                    Picker("Comparer", selection: Binding(get: { basis }, set: { chosenBasis = $0 })) {
                        ForEach(available) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("compareBasis")
                    .clearListRow(top: 0, bottom: 0)
                }
                .listSectionSpacing(14)
            }

            if let basis {
                let ranking = ValueCompare.rank(items, basis: basis)
                if let summary = ValueCompare.summary(ranking) {
                    Section {
                        AlertRow(symbol: "scalemass.fill", tone: .good, title: "Le plus avantageux", text: summary)
                    }
                }
                Section("Classement \(basis.phrase)") {
                    ForEach(Array(ranking.ranked.enumerated()), id: \.element.id) { index, item in
                        row(item, basis: basis, best: index == 0 && ranking.ranked.count > 1,
                            extraPercent: ranking.extraPercent(item))
                    }
                }
                if !ranking.suspicious.isEmpty {
                    Section {
                        ForEach(ranking.suspicious) { item in
                            row(item, basis: basis)
                        }
                    } header: {
                        Text("Prix à vérifier")
                    } footer: {
                        Text("Très loin des autres : la contenance ou le prix ont sans doute été mal enregistrés.")
                    }
                }
                if !ranking.others.isEmpty {
                    othersSection(ranking.others, title: "Contenance inconnue")
                }
            } else if !items.isEmpty {
                othersSection(items.sorted { $0.price < $1.price }, title: "Prix connus")
            }

            if items.isEmpty {
                emptyState(loading: loading, unavailable: results.pricesUnavailable)
            }

            if !model.state.compareEntries.isEmpty {
                Section {
                    Button("Effacer les produits notés (\(model.state.compareEntries.count))", role: .destructive) {
                        withAnimation { model.state.compareEntries.removeAll() }
                    }
                }
            }
        }
        .startsAtTop()
        .navigationTitle("Comparer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Noter un produit", systemImage: "plus") { showEditor = true }
                    .accessibilityIdentifier("compareAddManual")
            }
        }
        .sheet(isPresented: $showEditor, onDismiss: addPendingEntry) {
            ManualCompareEditor(currency: model.settings.currency) { entry in
                // Ajouté une fois la feuille fermée : la liste ne se met pas à jour pendant l'animation.
                pendingEntry = entry
            }
        }
        .task(id: query) {
            guard !query.isEmpty else { return }
            await model.loadSuggestions(for: query, pricesOnly: true)
        }
    }

    // MARK: Sections

    private func searchSection(loading: Bool) -> some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Steak haché, lait, œufs…", text: $draft)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { query = draft.trimmed }
                    .accessibilityIdentifier("compareQuery")
                if loading {
                    Spinner()
                } else if !draft.isEmpty {
                    Button {
                        draft = ""
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.secondary)
                            .easyToTap(12)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Effacer la recherche")
                }
            }
        }
        .listSectionSpacing(14)
    }

    /// Un produit trouvé ouvre sa fiche ; un produit noté à la main se supprime en glissant.
    @ViewBuilder
    private func row(_ item: ValueItem, basis: ValueBasis? = nil, best: Bool = false, extraPercent: Int? = nil) -> some View {
        let content = ValueRow(item: item, basis: basis, best: best, extraPercent: extraPercent)
        if item.isManual {
            content
                .swipeActions {
                    Button("Supprimer", systemImage: "trash", role: .destructive) { remove(item) }
                }
        } else {
            NavigationLink(value: item.product) { content }
        }
    }

    private func othersSection(_ others: [ValueItem], title: String) -> some View {
        Section {
            ForEach(others) { item in
                row(item)
            }
        } header: {
            Text(title)
        } footer: {
            Text("Sans poids ni nombre de pièces, impossible de les comparer : ils sont classés par prix.")
        }
    }

    @ViewBuilder
    private func emptyState(loading: Bool, unavailable: Bool) -> some View {
        if query.isEmpty {
            ContentUnavailableView {
                Label("Lequel revient le moins cher ?", systemImage: "scalemass")
            } description: {
                Text("10 steaks à 7,99\u{00A0}€ ou 2 steaks à 3,99\u{00A0}€\u{00A0}? Cherchez un produit, ou notez ceux que vous voyez en magasin.")
            } actions: {
                Button("Noter un produit") { showEditor = true }
                    .primaryButton()
            }
            .listRowBackground(Color.clear)
        } else if !loading && unavailable {
            ContentUnavailableView {
                Label("Prix indisponibles", systemImage: "wifi.exclamationmark")
            } description: {
                Text("Open Prices ne répond pas.")
            } actions: {
                Button("Réessayer") {
                    Task { await model.loadSuggestions(for: query, pricesOnly: true) }
                }
                .secondaryButton()
            }
            .listRowBackground(Color.clear)
        } else if !loading {
            ContentUnavailableView {
                Label("Aucun prix connu", systemImage: "tag.slash")
            } description: {
                Text("Notez les « \(query) » vus en magasin avec le bouton +.")
            }
            .listRowBackground(Color.clear)
        }
    }

    private func remove(_ item: ValueItem) {
        model.state.compareEntries.removeAll { "manual:" + $0.id.uuidString == item.id }
    }

    private func addPendingEntry() {
        guard let entry = pendingEntry else { return }
        pendingEntry = nil
        withAnimation {
            model.state.compareEntries.append(entry)
        }
        Log.info(.compare, "Produit noté : \(entry.name) à \(Fmt.price(entry.price, entry.currency))",
                 details: entry.item.pack.text ?? "contenance inconnue")
    }
}

/// Une ligne du classement : à gauche ce qu'on paie et ce qu'il y a dedans, à droite le seul prix à comparer.
struct ValueRow: View {
    let item: ValueItem
    var basis: ValueBasis? = nil
    var best = false
    var extraPercent: Int? = nil

    var body: some View {
        let unit = basis.flatMap { item.unitPrice($0) }
        HStack(spacing: 12) {
            ProductThumb(url: item.product.imageURL, size: 48, name: item.product.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.product.name).lineLimit(2)
                let details = Fmt.join(unit == nil ? nil : Fmt.price(item.price, item.currency), item.pack.text, item.product.brand)
                if !details.isEmpty {
                    Text(details)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let place = item.place {
                    Text(place)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.price(unit ?? item.price, item.currency))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(best ? Color.brand : Color.primary)
                if let basis, unit != nil {
                    Text(Fmt.join(basis.each, extraPercent.flatMap { $0 > 0 ? "+\($0)\(Fmt.nbsp)%" : nil }))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Noter un produit vu en magasin : nom, contenance, prix ; l'app montre ce qu'elle a compris.
struct ManualCompareEditor: View {
    @Environment(\.dismiss) private var dismiss
    let currency: String
    let onSave: (ManualCompareEntry) -> Void

    @State private var name = ""
    @State private var quantity = ""
    @State private var priceText = ""
    @State private var storeName = ""

    private var price: Double? {
        let cleaned = priceText.replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard let value = Double(cleaned), value > 0, value < 10_000 else { return nil }
        return value
    }

    private var pack: PackSize { PackSize.parse(name: name, quantity: quantity.nilIfBlank) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Produit : 10 steaks hachés", text: $name)
                        .accessibilityIdentifier("compareName")
                    TextField("Contenance (facultatif) : 10 x 100 g", text: $quantity)
                        .accessibilityIdentifier("compareQuantity")
                    TextField("Prix : 7,99", text: $priceText)
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier("comparePrice")
                    TextField("Magasin (facultatif)", text: $storeName)
                }

                Section("Ce que l'app a compris") {
                    if let text = pack.text {
                        LabeledContent("Contenance", value: text)
                    } else {
                        Text("Indiquez le poids ou le nombre de pièces pour pouvoir comparer.")
                            .foregroundStyle(.secondary)
                    }
                    if let price {
                        let item = ValueItem(id: "apercu", product: .custom(named: name.nilIfBlank ?? "Produit"),
                                             price: price, currency: currency, pack: pack)
                        ForEach(ValueBasis.allCases) { basis in
                            if let unit = item.unitPrice(basis), basis != .piece || (pack.count ?? 0) > 1 {
                                LabeledContent(basis.label,
                                               value: ValueCompare.unitPriceText(unit, basis: basis, currency: currency))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Noter un produit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") { save() }
                        .disabled(name.trimmed.isEmpty || price == nil)
                        .accessibilityIdentifier("compareSave")
                }
            }
        }
    }

    private func save() {
        guard let price, !name.trimmed.isEmpty else { return }
        onSave(ManualCompareEntry(name: name.trimmed, quantity: quantity.nilIfBlank?.trimmed, price: price,
                                  currency: currency, storeName: storeName.nilIfBlank?.trimmed))
        dismiss()
    }
}
