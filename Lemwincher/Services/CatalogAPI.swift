import Foundation

/// Catalogue complet des produits vendus en France (recherche Open Food Facts),
/// et produits qui ont des prix relevés (Open Prices).
enum CatalogAPI {
    private static let searchURL = "https://search.openfoodfacts.org/search"
    private static let fields = "code,product_name,product_name_fr,brands,quantity,product_quantity,product_quantity_unit,"
        + "image_front_small_url,nutriscore_grade,categories,categories_tags"

    /// Noms des champs de la recherche. Open Food Facts les a raccourcis le 25 décembre 2026 ; les anciens restent
    /// connus au cas où il reviendrait en arrière.
    enum Names: String {
        case current, former

        var category: String { self == .current ? "categories" : "categories_tags" }
        var country: String { self == .current ? "countries" : "countries_tags" }
        var other: Names { self == .current ? .former : .current }

        /// Ceux que le service a compris la dernière fois.
        static var understood: Names {
            get { UserDefaults.standard.string(forKey: "catalogNames").flatMap { Names(rawValue: $0) } ?? .current }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: "catalogNames") }
        }
    }

    /// Recherche par texte et/ou rayon. Sans texte : les produits les plus scannés d'abord.
    static func search(text: String?, rayon: Rayon?, page: Int, pageSize: Int = 30) async throws -> CatalogPage {
        let words = searchWords(text)
        let names = Names.understood
        // Noms de champs refusés : on essaie les autres, puis les mots seuls (sauf dans un rayon).
        var attempts: [Names?] = [names, names.other]
        if rayon == nil && !words.isEmpty { attempts.append(nil) }
        var refusal = APIError.status(400, nil)
        for attempt in attempts {
            do {
                let query = parameters(words: words, rayon: rayon, names: attempt, page: page, pageSize: pageSize)
                let response: CatalogResponse = try await HTTP.get(searchURL, query: query)
                if let attempt, attempt != names { Names.understood = attempt }
                // Doublons possibles entre pages : on les retire à l'affichage.
                return CatalogPage(items: response.hits,
                                   total: response.count,
                                   page: response.page,
                                   pageCount: min(response.pageCount, 100))
            } catch APIError.status(400, let detail) {
                refusal = .status(400, detail)
            }
        }
        throw refusal
    }

    /// La demande envoyée au service. Sans `names` : les mots seuls, sans pays ni ordre.
    static func parameters(words: String, rayon: Rayon?, names: Names?, page: Int, pageSize: Int) -> [String: String] {
        var parts = words.isEmpty ? [] : [words]
        var query = [
            "page": String(max(page, 1)),
            "page_size": String(pageSize),
            "langs": "fr",
            "fields": fields,
        ]
        if let names {
            let france = "\(names.country):\"en:france\""
            if let rayon { parts.append("\(names.category):\"\(rayon.tag)\"") }
            parts.append(france)
            if words.isEmpty {
                query["sort_by"] = "-unique_scans_n"
            } else {
                // Les produits que les gens scannent vraiment passent devant ; les autres suivent.
                parts.append("(unique_scans_n:[20 TO *]^10 OR \(france))")
            }
        }
        query["q"] = parts.joined(separator: " ")
        return query
    }

    /// Les mots à chercher, sans les signes ni les mots (« OR », « NOT ») qui sont des commandes pour le service.
    static func searchWords(_ text: String?) -> String {
        (text ?? "")
            .lowercased()
            .replacingOccurrences(of: #"[^\p{L}\p{M}\p{N}\s'’%,.\&/+\-]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?<!\S)[\-+/\&.,'’]+"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

extension OpenPricesAPI {
    /// Produits d'un rayon qui ont au moins un prix relevé, les plus relevés d'abord.
    static func pricedProducts(category: String, nameContains text: String?, page: Int,
                               size: Int = 30) async throws -> (products: [OPProduct], hasMore: Bool) {
        var query = [
            "categories_tags__contains": category,
            "price_count__gte": "1",
            "order_by": "-price_count",
            "size": String(size),
            "page": String(max(page, 1)),
        ]
        if let text = text?.trimmed, !text.isEmpty {
            query["product_name__like"] = text
        }
        let result: OPPage<OPProduct> = try await HTTP.get("https://prices.openfoodfacts.org/api/v1/products", query: query)
        let total = result.total ?? 0
        return (result.items, page * size < total)
    }
}
