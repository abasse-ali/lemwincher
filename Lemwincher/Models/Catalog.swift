import Foundation

/// Un rayon du catalogue (catégorie Open Food Facts).
struct Rayon: Identifiable, Hashable {
    /// Catégorie Open Food Facts, ex. "en:dairies".
    let tag: String
    let name: String
    /// Symbole SF.
    let icon: String

    var id: String { tag }

    static let all: [Rayon] = [
        Rayon(tag: "en:fruits-and-vegetables-based-foods", name: "Fruits et légumes", icon: "carrot.fill"),
        Rayon(tag: "en:meats", name: "Viandes", icon: "frying.pan.fill"),
        Rayon(tag: "en:seafood", name: "Poissons", icon: "fish.fill"),
        Rayon(tag: "en:dairies", name: "Produits laitiers", icon: "drop.fill"),
        Rayon(tag: "en:cheeses", name: "Fromages", icon: "triangle.fill"),
        Rayon(tag: "en:eggs", name: "Œufs", icon: "oval.portrait.fill"),
        Rayon(tag: "en:breakfasts", name: "Petit-déjeuner", icon: "sun.horizon.fill"),
        Rayon(tag: "en:breakfast-cereals", name: "Céréales", icon: "leaf.fill"),
        Rayon(tag: "en:pastas", name: "Pâtes", icon: "fork.knife"),
        Rayon(tag: "en:rices", name: "Riz", icon: "circle.grid.3x3.fill"),
        Rayon(tag: "en:canned-foods", name: "Conserves", icon: "cylinder.fill"),
        Rayon(tag: "en:condiments", name: "Sauces et condiments", icon: "flask.fill"),
        Rayon(tag: "en:biscuits-and-cakes", name: "Biscuits et gâteaux", icon: "birthday.cake.fill"),
        Rayon(tag: "en:chocolates", name: "Chocolat", icon: "square.grid.3x3.fill"),
        Rayon(tag: "en:salty-snacks", name: "Apéritif", icon: "popcorn.fill"),
        Rayon(tag: "en:frozen-foods", name: "Surgelés", icon: "snowflake"),
        Rayon(tag: "en:meals", name: "Plats préparés", icon: "takeoutbag.and.cup.and.straw.fill"),
        Rayon(tag: "en:beverages", name: "Boissons", icon: "wineglass.fill"),
        Rayon(tag: "en:waters", name: "Eaux", icon: "waterbottle.fill"),
        Rayon(tag: "en:coffees", name: "Café", icon: "cup.and.saucer.fill"),
        Rayon(tag: "en:baby-foods", name: "Bébé", icon: "stroller.fill"),
    ]
}

/// Un produit du catalogue Open Food Facts.
struct CatalogItem: Identifiable, Hashable {
    let product: Product
    /// "a" … "e", si connu.
    let nutriScore: String?

    var id: String { product.code }
}

struct CatalogPage {
    let items: [CatalogItem]
    let total: Int
    let page: Int
    let pageCount: Int

    var hasMore: Bool { page < pageCount }
}

// MARK: - Décodage de la recherche Open Food Facts (search.openfoodfacts.org)

struct CatalogResponse: Decodable {
    let hits: [CatalogItem]
    let count: Int
    let page: Int
    let pageCount: Int

    private enum CodingKeys: String, CodingKey {
        case hits, count, page, pageCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? c.decode([Lossy<CatalogHit>].self, forKey: .hits)) ?? []
        hits = raw.compactMap { $0.value?.item }
        count = c.lossyInt(.count) ?? hits.count
        page = c.lossyInt(.page) ?? 1
        pageCount = c.lossyInt(.pageCount) ?? 1
    }
}

struct CatalogHit: Decodable {
    let item: CatalogItem?

    private enum CodingKeys: String, CodingKey {
        case code, productName, productNameFr, brands, quantity, productQuantity, productQuantityUnit
        case imageFrontSmallUrl, nutriscoreGrade, categories, categoriesTags
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let code = c.lossyString(.code), code.isBarcodeLike,
              let name = Product.readableName(c.lossyString(.productNameFr))
                ?? Product.readableName(c.lossyString(.productName)) else {
            item = nil
            return
        }
        // "brands" : liste (« xx:Yoplait ») ou texte séparé par des virgules.
        let brands = (try? c.decode([String?].self, forKey: .brands))?.compactMap { $0 }
            ?? c.lossyString(.brands)?.components(separatedBy: ",") ?? []
        // Deux noms selon la version du service.
        let categories = (try? c.decode([String].self, forKey: .categoriesTags))
            ?? (try? c.decode([String].self, forKey: .categories))
        let grade = c.lossyString(.nutriscoreGrade)?.lowercased()
        let product = Product(code: code,
                              name: name,
                              brand: brands.lazy.compactMap(BrandName.readable).first,
                              quantity: Product.readableQuantity(c.lossyString(.quantity)),
                              imageURL: c.lossyString(.imageFrontSmallUrl),
                              unitQuantity: c.lossyDouble(.productQuantity),
                              unitName: c.lossyString(.productQuantityUnit),
                              categories: categories)
        item = CatalogItem(product: product,
                           nutriScore: ["a", "b", "c", "d", "e"].contains(grade ?? "") ? grade : nil)
    }
}

/// Une marque telle que la donne le catalogue (« xx:Yoplait », ou en raccourci « xx:bouton-d-or ») → telle qu'on la lit.
enum BrandName {
    static func readable(_ raw: String) -> String? {
        let name = raw.trimmed.replacingOccurrences(of: "^[a-z]{2}:", with: "", options: .regularExpression).trimmed
        guard !name.isEmpty else { return nil }
        // Écrite par une personne : gardée telle quelle.
        guard name.range(of: "^[a-z0-9]+(-[a-z0-9]+)*$", options: .regularExpression) != nil else { return name }
        if let known = known[name] { return known }
        if name.count <= 2 { return name.uppercased() }

        var words: [String] = []
        var elided = ""
        let pieces = name.split(separator: "-").map(String.init)
        for (index, piece) in pieces.enumerated() {
            let next = index + 1 < pieces.count ? pieces[index + 1] : ""
            if piece == "s", let last = words.popLast() {
                // « lay-s » → « Lay's »
                words.append(last + "'s")
            } else if ["d", "l"].contains(piece), let letter = next.first, "aeiouyh".contains(letter) {
                // « bouton-d-or » → « Bouton d'Or »
                elided = (words.isEmpty ? piece.uppercased() : piece) + "'"
            } else {
                // « reflets-de-france » → « Reflets de France », « nestle-dessert » → « Nestlé Dessert »
                let small = !words.isEmpty && elided.isEmpty && smallWords.contains(piece)
                let capital: String = piece.prefix(1).uppercased() + piece.dropFirst()
                words.append(elided + (small ? piece : known[piece] ?? capital))
                elided = ""
            }
        }
        return words.joined(separator: " ")
    }

    private static let smallWords: Set<String> = ["a", "au", "aux", "de", "des", "di", "du", "en", "et", "la", "le", "les",
                                                  "nos", "qui", "sur"]

    /// Marques courantes que leur raccourci ne permet pas de deviner (accents, signes).
    private static let known = [
        "benedicta": "Bénédicta", "bledina": "Blédina", "brets": "Bret's",
        "c-est-qui-le-patron": "C'est qui le Patron ?!", "coca-cola": "Coca-Cola", "coeur-de-lion": "Cœur de Lion",
        "connetable": "Connétable", "cote-d-or": "Côte d'Or", "d-aucy": "d'aucy", "delisse": "Délisse",
        "elle-vire": "Elle & Vire", "ethiquable": "Éthiquable", "fin-carre": "Fin Carré", "gerble": "Gerblé",
        "good-gout": "Good Goût", "haagen-dazs": "Häagen-Dazs", "hepar": "Hépar",
        "itineraire-de-nos-regions": "Itinéraire de nos Régions", "j-d-gross": "J. D. Gross",
        "jardin-bio-etic": "Jardin Bio étic", "la-mere-poulard": "La Mère Poulard", "m-m-s": "M&M's",
        "maitre-coq": "Maître Coq", "marque-repere": "Marque Repère", "mcvitie-s": "McVitie's",
        "nescafe": "Nescafé", "nestle": "Nestlé", "paturages": "Pâturages", "pom-potes": "Pom'Potes",
        "president": "Président", "saint-eloi": "Saint Éloi", "st-moret": "St Môret",
    ]
}
