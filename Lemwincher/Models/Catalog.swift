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
        case code, productName, productNameFr, brands, quantity, imageFrontSmallUrl, nutriscoreGrade, categoriesTags
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let code = c.lossyString(.code), code.isBarcodeLike,
              let name = c.lossyString(.productNameFr)?.nilIfBlank ?? c.lossyString(.productName)?.nilIfBlank else {
            item = nil
            return
        }
        // "brands" : liste (nouvelle API) ou texte séparé par des virgules.
        var brand: String? = nil
        if let list = try? c.decodeIfPresent([String].self, forKey: .brands) {
            brand = list.first?.nilIfBlank
        } else if let text = c.lossyString(.brands) {
            brand = Product.mainBrand(text)
        }
        let grade = c.lossyString(.nutriscoreGrade)?.lowercased()
        let product = Product(code: code,
                              name: name.trimmed,
                              brand: brand,
                              quantity: c.lossyString(.quantity)?.nilIfBlank,
                              imageURL: c.lossyString(.imageFrontSmallUrl),
                              unitQuantity: nil,
                              unitName: nil,
                              categories: try? c.decodeIfPresent([String].self, forKey: .categoriesTags))
        item = CatalogItem(product: product,
                           nutriScore: ["a", "b", "c", "d", "e"].contains(grade ?? "") ? grade : nil)
    }
}
