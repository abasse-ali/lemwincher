import SwiftUI
import UIKit

// MARK: - Formats, extensions (couleurs et cartes : Theme.swift)

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nilIfBlank: String? { trimmed.isEmpty ? nil : self }
    /// 8 à 14 chiffres : EAN-8, UPC, EAN-13, GTIN-14.
    var isBarcodeLike: Bool { (8...14).contains(count) && allSatisfy { $0.isASCII && $0.isNumber } }
    /// Phrase dont « 60 % », « mot » ou « ? » ne se coupent pas en fin de ligne (espaces insécables du français).
    var unbroken: String {
        replacingOccurrences(of: " (?=[%€»:;!?])", with: Fmt.nbsp, options: .regularExpression)
            .replacingOccurrences(of: "« ", with: "«" + Fmt.nbsp)
    }
}

extension Error {
    var isCancellation: Bool {
        if self is CancellationError { return true }
        if let urlError = self as? URLError, urlError.code == .cancelled { return true }
        return false
    }
}

enum Fmt {
    /// Format français quelle que soit la langue de l'iPhone : « 2,35 € », « 1 500 KMF », « 3 oct. 2026 ».
    static let french = Locale(identifier: "fr_FR")
    /// Espace insécable : un nombre ne se sépare jamais de son unité en fin de ligne.
    static let nbsp = "\u{00A0}"

    static func price(_ value: Double, _ currency: String) -> String {
        value.formatted(.currency(code: currency).locale(french))
    }

    /// « 104 € », pour les graphiques.
    static func wholePrice(_ value: Double, _ currency: String) -> String {
        value.formatted(.currency(code: currency).precision(.fractionLength(0)).locale(french))
    }

    /// « 1,5 », « 33 », « 0,25 » (2 décimales au plus).
    static func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(french))
    }

    /// « 10 000 »
    static func count(_ value: Int) -> String {
        value.formatted(.number.locale(french))
    }

    /// « 12,50 », pour un champ de saisie.
    static func amount(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)).grouping(.never).locale(french))
    }

    /// « Euro (€) »
    static func currencyName(_ code: String) -> String {
        guard let name = french.localizedString(forCurrencyCode: code) else { return code }
        return name.prefix(1).uppercased() + name.dropFirst() + " (\(symbol(code)))"
    }

    /// « € », « KMF »
    static func symbol(_ code: String) -> String {
        price(0, code).filter { !$0.isNumber && !",.".contains($0) }.trimmed
    }

    static func distance(_ meters: Double) -> String {
        // À partir de 995 m, l'arrondi donnerait « 1000 m ».
        if meters < 995 {
            return "\(Int((meters / 10).rounded()) * 10)\(nbsp)m"
        }
        let precise = meters < 100_000
        return String(format: precise ? "%.1f" : "%.0f", meters / 1000).replacingOccurrences(of: ".", with: ",") + "\(nbsp)km"
    }

    static func day(_ date: Date) -> String {
        if date == .distantPast { return "date inconnue" }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "aujourd'hui" }
        if calendar.isDateInYesterday(date) { return "hier" }
        let days = calendar.dateComponents([.day],
                                           from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: Date())).day ?? 0
        if days > 1 && days < 31 { return "il y a \(days) j".replacingOccurrences(of: " ", with: nbsp) }
        return date.formatted(.dateTime.day().month(.abbreviated).year().locale(french))
    }

    /// Assemble les morceaux non vides avec « · », qui ne commence jamais une ligne.
    static func join(_ parts: String?...) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\(nbsp)· ")
    }

    /// Prix d'un carburant au litre : "1,849 €" ; sans le signe sur une carte, où la place manque.
    static func fuel(_ value: Double, symbol: Bool = true) -> String {
        String(format: "%.3f", value).replacingOccurrences(of: ".", with: ",") + (symbol ? "\(nbsp)€" : "")
    }

    /// "à l'instant", "il y a 25 min", "il y a 3 h", puis la date.
    static func ago(_ date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "à l'instant" }
        if seconds < 3600 { return "il y a \(Int(seconds / 60)) min".replacingOccurrences(of: " ", with: nbsp) }
        if seconds < 24 * 3600 { return "il y a \(Int(seconds / 3600)) h".replacingOccurrences(of: " ", with: nbsp) }
        return day(date)
    }

    /// "+8 %", "−12 %".
    static func percent(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return (rounded > 0 ? "+" : rounded < 0 ? "−" : "") + "\(abs(rounded))\(nbsp)%"
    }
}

// MARK: - Navigation commune

extension View {
    /// Destinations partagées par tous les onglets : fiche magasin et comparatif produit.
    func appDestinations() -> some View {
        self
            .navigationDestination(for: Store.self) { store in
                StoreDetailView(store: store)
            }
            .navigationDestination(for: Product.self) { product in
                ProductCompareView(product: product)
            }
            .navigationDestination(for: Rayon.self) { rayon in
                RayonView(rayon: rayon)
            }
            .navigationDestination(for: Recipe.self) { recipe in
                RecipeDetailView(recipe: recipe)
            }
            .navigationDestination(for: TrackedPageRoute.self) { route in
                TrackedPageView(pageID: route.id)
            }
            .navigationDestination(for: ValueCompareRoute.self) { route in
                ValueCompareView(initialQuery: route.query)
            }
    }
}

// MARK: - Images

/// Image du web sur fond blanc ; `placeholder` en attendant, ou si elle manque.
struct RemotePhoto<Placeholder: View>: View {
    let url: String?
    let size: CGFloat
    var inset: CGFloat = 0
    @ViewBuilder var placeholder: Placeholder
    @Environment(\.displayScale) private var displayScale
    @State private var loaded: (address: String, image: UIImage)? = nil

    private var pixels: Int { Int((size * displayScale).rounded(.up)) }

    private var image: UIImage? {
        guard let url else { return nil }
        if let loaded, loaded.address == url { return loaded.image }
        return URL(string: url).flatMap { Photos.cached($0, pixels: pixels) }
    }

    var body: some View {
        // Par-dessus un carré vide : un emoji ou une initiale ne compte pas comme le texte de la ligne (dans une liste,
        // le trait entre deux lignes part du premier texte).
        Color.clear
            .frame(width: size, height: size)
            .overlay {
                ZStack {
                    if let image {
                        Color.white
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(inset)
                    } else {
                        placeholder
                    }
                }
            }
            .task(id: url) {
                guard let url, let address = URL(string: url),
                      let image = await Photos.load(address, pixels: pixels) else { return }
                loaded = (url, image)
            }
    }
}

/// Photo d'un produit (prise sur fond blanc : elle reste nette en mode sombre) ; sans photo, un emoji d'après
/// son nom (🥚 Œufs, 🍌 Bananes) ou un panier.
struct ProductThumb: View {
    let url: String?
    var size: CGFloat = 44
    var name: String? = nil

    var body: some View {
        RemotePhoto(url: url, size: size, inset: size * 0.06) {
            ZStack {
                Look.fill
                if let emoji = name.flatMap({ ProductEmoji.emoji(for: $0) }) {
                    Text(emoji).font(.system(size: size * 0.5))
                } else {
                    Image(systemName: "basket")
                        .font(.system(size: size * 0.38))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityHidden(true)
        }
        .clipShape(.rect(cornerRadius: size * 0.22))
    }
}

/// Logo d'un magasin ; s'il manque, l'initiale de l'enseigne, sinon une vitrine.
struct StoreLogo: View {
    let url: String?
    var size: CGFloat = 40
    var systemImage = "storefront"
    /// Enseigne (clé de `Chain.key` ou nom), pour son initiale.
    var chainKey: String? = nil

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
        RemotePhoto(url: url, size: size, inset: size * 0.1) {
            if let initials = ChainInitials.of(chainKey) {
                ChainMonogram(text: initials, size: size)
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(.secondary)
                    .frame(width: size, height: size)
                    .background(Look.fill)
                    .accessibilityHidden(true)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
    }
}

// MARK: - Étiquettes

/// « Ouvert · ferme à 20h » en vert, « Fermé · ouvre à 8h30 » en gris.
struct OpenStatusLabel: View {
    let hours: OpeningHours

    var body: some View {
        let now = Date()
        Text(hours.statusText(at: now))
            .font(.footnote.weight(.medium))
            .foregroundStyle(hours.status(at: now).isOpen ? Color.brand : Color.secondary)
            .lineLimit(1)
    }
}

struct PromoBadge: View {
    /// 24 → « −24 % » ; sans remise connue, « Promo ».
    var percent: Int? = nil

    var body: some View {
        Pill(text: percent.map { Fmt.percent(-Double($0)) } ?? "Promo", tone: .good)
    }
}

/// Prix d'une enseigne par rapport à la moyenne : vert si elle est moins chère.
struct ChainIndexBadge: View {
    let entry: ChainIndexEntry

    var body: some View {
        Pill(text: entry.differenceText, tone: entry.index < 99.5 ? .good : .plain)
    }
}

/// Couleurs officielles du Nutri-Score, de l'Éco-Score et de NOVA.
enum ScoreColor {
    private static let scale = [
        Color(red: 0.0, green: 0.52, blue: 0.25),
        Color(red: 0.52, green: 0.74, blue: 0.17),
        Color(red: 0.98, green: 0.78, blue: 0.0),
        Color(red: 0.93, green: 0.48, blue: 0.0),
        Color(red: 0.89, green: 0.18, blue: 0.12),
    ]

    static func grade(_ letter: String) -> Color {
        ["a", "b", "c", "d"].firstIndex(of: letter.lowercased()).map { scale[$0] } ?? scale[4]
    }

    static func nova(_ group: Int) -> Color {
        [1: scale[0], 2: scale[2], 3: scale[3]][group] ?? scale[4]
    }
}

/// Lettre ou chiffre d'un score, sur sa couleur officielle.
struct ScoreBadge: View {
    let text: String
    let color: Color
    var size: CGFloat = 36

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: .rect(cornerRadius: size * 0.25))
    }
}

/// Nutri-Score en petit, au bout d'une ligne.
struct NutriScoreTag: View {
    let grade: String

    var body: some View {
        ScoreBadge(text: grade, color: ScoreColor.grade(grade), size: 24)
            .accessibilityLabel("Nutri-Score \(grade.uppercased())")
    }
}

// MARK: - Fiche d'un produit

/// Nutri-Score, NOVA, Éco-Score, labels et allergènes.
struct ProductFactsView: View {
    let facts: ProductFacts

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if facts.nutriScore != nil || facts.nova != nil || facts.ecoScore != nil {
                HStack(spacing: 0) {
                    if let grade = facts.nutriScore {
                        score("Nutri-Score", grade, ScoreColor.grade(grade))
                    }
                    if let nova = facts.nova {
                        score("NOVA", "\(nova)", ScoreColor.nova(nova))
                    }
                    if let grade = facts.ecoScore {
                        score("Éco-Score", grade, ScoreColor.grade(grade))
                    }
                }
            }
            if !facts.labels.isEmpty {
                InlineLabel(facts.labels.joined(separator: " · "), systemImage: "checkmark.seal")
            }
            if !facts.allergens.isEmpty {
                InlineLabel("Allergènes : " + facts.allergens.joined(separator: ", "), systemImage: "exclamationmark.circle")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.vertical, 4)
    }

    private func score(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 6) {
            ScoreBadge(text: value, color: color)
            Text(title)
                .font(.caption)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(value.uppercased())")
    }
}

/// Une information de la fiche : son nom en petit, sa valeur dessous.
private struct FactRow: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Description du produit : ingrédients, origine, conservation, nutrition pour 100 g.
struct ProductDescriptionSection: View {
    let facts: ProductFacts
    @State private var showIngredients = false

    var body: some View {
        Section {
            if let category = facts.category {
                FactRow(title: "Catégorie", text: category)
            }
            if let ingredients = facts.ingredientsText {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ingrédients")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(ingredients)
                        .font(.subheadline)
                        .lineLimit(showIngredients ? nil : 4)
                        .fixedSize(horizontal: false, vertical: true)
                    if ingredients.count > 180 {
                        Button(showIngredients ? "Réduire" : "Lire la suite") {
                            withAnimation(.snappy) { showIngredients.toggle() }
                        }
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                    }
                }
            }
            if !facts.additives.isEmpty {
                FactRow(title: facts.additives.count == 1 ? "1 additif" : "\(facts.additives.count) additifs",
                        text: facts.additives.map(Additives.label).joined(separator: ", "))
            }
            if let origins = facts.origins {
                FactRow(title: "Origine", text: origins)
            }
            if let places = facts.manufacturingPlaces {
                FactRow(title: "Fabriqué à", text: places)
            }
            if let stores = facts.stores {
                FactRow(title: "Vendu chez", text: stores)
            }
            if let conservation = facts.conservation {
                FactRow(title: "Conservation", text: conservation)
            }
            if !facts.nutrition.isEmpty {
                DisclosureGroup("Valeurs nutritionnelles pour 100 g") {
                    ForEach(facts.nutrition.rows) { row in
                        LabeledContent {
                            Text(row.value).monospacedDigit()
                        } label: {
                            Text(row.label)
                                .foregroundStyle(row.indent ? Color.secondary : Color.primary)
                                .padding(.leading, row.indent ? 14 : 0)
                        }
                        .font(.subheadline)
                    }
                }
                .font(.subheadline)
            }
        } header: {
            Text("Description")
        } footer: {
            Text("Source : Open Food Facts. En cas d'allergie, vérifiez l'emballage.")
        }
    }
}

// MARK: - Alertes

/// Icône, titre, explication.
struct AlertRow: View {
    let symbol: String
    var tone: Tone = .plain
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tone.color)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.unbroken).font(.headline)
                Text(text.unbroken)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// En haut de la fiche d'un produit (après un scan) : rappel en cours (défaut, contamination, intoxication),
/// porc, gélatine, additifs d'origine animale possible, promotions relevées.
struct ProductAlertsSection: View {
    @Environment(AppModel.self) private var model
    let product: Product
    let facts: ProductFacts?
    /// Prix relevés autour de soi (Open Prices et vos relevés), pour repérer les promos.
    let observations: [PriceObservation]

    var body: some View {
        let recall = model.recall(for: product.code)
        let noPork = model.settings.noPork
        let porkByName = DietFilter.isPork(name: product.name, categories: product.categories)
        let pork = porkByName || facts?.containsPork == true
        let gelatin = facts?.unspecifiedGelatin == true
        let animalAdditives = facts?.possiblyAnimalAdditives ?? []
        let promos = Array(PriceEngine.promotions(in: observations).prefix(3))

        if recall != nil || (noPork && (pork || gelatin || !animalAdditives.isEmpty)) || !promos.isEmpty {
            Section {
                if let recall {
                    RecallBanner(recall: recall)
                }
                if noPork && pork {
                    AlertRow(symbol: "exclamationmark.octagon.fill", tone: .alert,
                             title: "Contient du porc",
                             text: porkByName ? "D'après le nom du produit." : "D'après sa liste d'ingrédients.")
                } else if noPork && gelatin {
                    AlertRow(symbol: "questionmark.circle",
                             title: "Contient de la gélatine",
                             text: "Son origine n'est pas précisée : elle vient souvent du porc.")
                }
                if noPork && !pork && !animalAdditives.isEmpty {
                    AlertRow(symbol: "questionmark.circle",
                             title: "Additifs parfois d'origine animale",
                             text: animalAdditives.map(Additives.label).joined(separator: ", ")
                                + ". Cherchez « d'origine végétale » sur l'emballage.")
                }
                ForEach(promos) { promo in
                    let obs = promo.observation
                    AlertRow(symbol: "tag.fill", tone: .good,
                             title: "Promo : \(Fmt.price(obs.price, obs.currency)) chez \(obs.storeName)"
                                + (promo.discountPercent.map { " (−\($0) %)" } ?? ""),
                             text: Fmt.join("Relevée \(Fmt.day(obs.date))",
                                            promo.regularPrice.map { "prix habituel \(Fmt.price($0, obs.currency))" }))
                }
            }
        }
    }
}

/// Produit rappelé : motif, risque, et la conduite à tenir au toucher.
struct RecallBanner: View {
    let recall: Recall
    var productName: String? = nil

    var body: some View {
        NavigationLink {
            RecallDetailView(recall: recall)
        } label: {
            AlertRow(symbol: "exclamationmark.triangle.fill", tone: .alert,
                     title: productName.map { "Rappel : \($0)" } ?? "Ce produit est rappelé",
                     text: Fmt.join(recall.reason, recall.risks).nilIfBlank ?? "Vérifiez le lot sur l'emballage.")
        }
    }
}

// MARK: - Lignes

struct ProductRow: View {
    let product: Product
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: product.imageURL, size: 48, name: product.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(product.name).lineLimit(2)
                let details = Fmt.join(product.brand, product.quantity)
                if !details.isEmpty {
                    Text(details).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                if let subtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(Color.brand)
                }
            }
        }
    }
}

/// Un prix relevé : produit, magasin, date.
struct ObservationRow: View {
    let obs: PriceObservation
    var showStore: Bool = true
    var distance: Double? = nil

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: obs.imageURL, size: 48, name: obs.productName)
            VStack(alignment: .leading, spacing: 2) {
                Text(obs.productName).lineLimit(2)
                Text(Fmt.join(showStore ? Optional(obs.storeName) : obs.brand,
                              distance.map { Fmt.distance($0) },
                              Fmt.day(obs.date),
                              obs.source == .mine ? "votre relevé" : nil))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Fmt.price(obs.price, obs.currency))
                    .font(.headline.monospacedDigit())
                    .fixedSize()
                if let unitPrice = obs.unitPriceText {
                    Text(unitPrice).font(.caption).foregroundStyle(.secondary).fixedSize()
                }
                if obs.isDiscounted { PromoBadge() }
            }
        }
    }
}

/// Une ligne du comparatif d'un produit entre magasins.
struct CompareRow: View {
    let obs: PriceObservation
    let rank: Int
    let distance: Double?
    let cheapest: Bool
    var favorite: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            RankDisc(rank: rank, best: cheapest)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(obs.storeName).font(.headline).lineLimit(2)
                    if favorite { FavoriteMark() }
                }
                if let address = obs.storeAddress?.nilIfBlank {
                    Text(address)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(Fmt.join(distance.map { Fmt.distance($0) }, Fmt.day(obs.date),
                              obs.source == .mine ? "votre relevé" : nil))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Fmt.price(obs.price, obs.currency))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(cheapest ? Color.brand : Color.primary)
                    .fixedSize()
                if let unitPrice = obs.unitPriceText {
                    Text(unitPrice).font(.caption).foregroundStyle(.secondary).fixedSize()
                }
                if obs.isDiscounted { PromoBadge() }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Étoile des magasins et recettes favoris.
struct FavoriteMark: View {
    var body: some View {
        Image(systemName: "star.fill")
            .font(.caption)
            .foregroundStyle(Color.brand)
            .accessibilityLabel("Favori")
    }
}

/// Vrai prix d'un produit dans une enseigne, avec la date du relevé ; à quelle distance est son magasin le plus proche,
/// sinon où le prix a été relevé.
struct ChainEstimateRow: View {
    let estimate: ChainEstimate
    let nearestStore: Store?
    let distance: Double?
    let cheapest: Bool

    private var subtitle: String {
        Fmt.join(distance.map { Fmt.distance($0) } ?? estimate.reference?.storeName,
                 estimate.reference.map { Fmt.day($0.date) })
    }

    var body: some View {
        HStack(spacing: 12) {
            StoreLogo(url: nearestStore?.displayLogoURL ?? Chain.logoURL(brand: estimate.name),
                      chainKey: nearestStore?.chainKey ?? estimate.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(estimate.name).font(.headline).lineLimit(1)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(Fmt.price(estimate.displayPrice, estimate.currency))
                .font(.headline.monospacedDigit())
                .foregroundStyle(cheapest ? Color.brand : Color.primary)
                .fixedSize()
        }
    }
}

struct StoreRow: View {
    let store: Store
    let distance: Double?
    var chainEntry: ChainIndexEntry? = nil
    var favorite: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            StoreLogo(url: store.displayLogoURL, size: 44, chainKey: store.chainKey)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(store.name).font(.headline).lineLimit(1)
                    if favorite { FavoriteMark() }
                }
                if let address = store.address {
                    Text(address).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                if let hours = store.hours {
                    OpenStatusLabel(hours: hours)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                if let distance {
                    Text(Fmt.distance(distance))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                if let chainEntry, chainEntry.index < 99.5 {
                    ChainIndexBadge(entry: chainEntry)
                }
            }
        }
    }
}

// MARK: - Chargement

extension View {
    /// Charge une fois par valeur : au retour d'une fiche, la page est restée où elle en était. `load` renvoie false
    /// quand il n'a pas abouti, pour recommencer au prochain passage.
    func loads<ID: Equatable>(for id: ID, _ load: @escaping @MainActor () async -> Bool) -> some View {
        modifier(LoadOnce(id: id, load: load))
    }
}

private struct LoadOnce<ID: Equatable>: ViewModifier {
    let id: ID
    let load: @MainActor () async -> Bool
    @State private var loaded: ID? = nil

    func body(content: Content) -> some View {
        content.task(id: id) {
            guard loaded != id else { return }
            if await load(), !Task.isCancelled { loaded = id }
        }
    }
}

// MARK: - Position inconnue

/// Écran affiché quand on n'a ni position ni domicile.
struct LocationNeededView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = model.locationManager.authorization
        if status == .denied || status == .restricted {
            ContentUnavailableView {
                Label("Localisation désactivée", systemImage: "location.slash")
            } description: {
                Text("Autorisez-la dans les Réglages de l'iPhone, ou indiquez votre adresse dans les réglages de l'app.")
            } actions: {
                Button("Ouvrir les Réglages de l'iPhone") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .primaryButton()
                Button("Indiquer mon adresse") { model.showSettings = true }
            }
        } else if status == .notDetermined {
            ContentUnavailableView {
                Label("Où faites-vous vos courses ?", systemImage: "location")
            } description: {
                Text("Votre position sert à trouver les magasins proches et à comparer leurs prix.")
            } actions: {
                Button("Autoriser la localisation") { model.locationManager.request() }
                    .primaryButton()
                Button("Indiquer mon adresse") { model.showSettings = true }
            }
        } else {
            ContentUnavailableView {
                Spinner()
                    .controlSize(.large)
            } description: {
                Text(model.locationManager.lastError ?? "Recherche de votre position…")
            } actions: {
                Button("Réessayer") { model.locationManager.request() }
            }
        }
    }
}
