import Foundation

/// Emoji d'un produit courant (« Œufs » → 🥚) : vignette des produits sans photo (liste, rayons).
enum ProductEmoji {
    /// Mots-clés (minuscules, sans accents) → emoji, essayés dans l'ordre : les expressions précises passent
    /// avant les mots seuls (« pain au chocolat » avant « chocolat » et « pain », « lait de coco » avant « lait »).
    /// Un mot-clé trouve les mots qui commencent par lui (« oeuf » → « oeufs ») ; terminé par une espace,
    /// il doit être le mot entier (« lait » ne doit pas trouver « laitue », ni « mais » « maison »).
    private static let table: [(keys: [String], emoji: String)] = [
        (["croissant", "viennoiserie", "pain au chocolat", "pains au chocolat", "madeleine", "brioche"], "🥐"),
        (["pomme de terre", "pommes de terre", "patate", "frites", "puree"], "🥔"),
        (["pate a tartiner", "nutella", "nocciolata", "chocolat", "cacao"], "🍫"),
        (["lait de coco", "noix de coco", "coco"], "🥥"),
        (["huile", "vinaigre", "olive"], "🫒"),
        (["jus", "nectar", "smoothie"], "🧃"),
        (["eau ", "eaux ", "cristaline", "evian", "volvic"], "💧"),
        (["cafe", "expresso", "capsule"], "☕"),
        (["the ", "thes ", "infusion", "tisane"], "🍵"),
        (["soda", "cola", "limonade", "sirop"], "🥤"),
        (["biere", "vin ", "vins ", "cidre"], "🍷"),
        (["oeuf"], "🥚"),
        (["yaourt", "yogourt", "skyr", "fromage blanc", "petit suisse", "petits suisses", "creme dessert"], "🥣"),
        (["lait ", "laits "], "🥛"),
        (["beurre", "margarine"], "🧈"),
        (["fromage", "emmental", "comte", "camembert", "mozzarella", "gruyere", "raclette", "chevre",
          "parmesan", "brie", "roquefort", "feta", "cheddar"], "🧀"),
        (["creme"], "🥛"),
        (["pain", "baguette", "biscotte"], "🥖"),
        (["cereale", "muesli", "granola", "flocons d avoine", "porridge"], "🥣"),
        (["biscuit", "cookie", "gateau", "gaufre", "galette"], "🍪"),
        (["confiture", "miel", "pate de fruit"], "🍯"),
        (["pates", "spaghetti", "tagliatelle", "penne", "fusilli", "macaroni", "coquillette", "lasagne", "ravioli"], "🍝"),
        (["riz"], "🍚"),
        (["semoule", "couscous", "boulgour", "quinoa", "farine"], "🌾"),
        (["lentille", "pois chiche", "haricot rouge", "haricots rouges", "flageolet"], "🫘"),
        (["poulet", "volaille", "dinde", "cuisse", "aiguillette"], "🍗"),
        (["boeuf", "steak", "viande", "agneau", "veau", "merguez", "kebab", "hache"], "🥩"),
        (["saumon", "poisson", "cabillaud", "colin", "thon", "sardine", "maquereau", "truite", "merlu"], "🐟"),
        (["crevette", "gambas", "fruits de mer"], "🦐"),
        (["pizza"], "🍕"),
        (["sandwich", "wrap", "burger", "hamburger"], "🥪"),
        (["soupe", "veloute", "bouillon"], "🍲"),
        (["glace", "sorbet", "esquimau"], "🍦"),
        (["sel ", "poivre", "epice", "curry", "paprika", "cumin"], "🧂"),
        (["sucre"], "🍬"),
        (["ketchup", "mayonnaise", "moutarde", "sauce", "pesto", "conserve", "boite"], "🥫"),
        (["banane"], "🍌"),
        (["pomme", "compote"], "🍎"),
        (["poire"], "🍐"),
        (["orange", "clementine", "mandarine"], "🍊"),
        (["citron"], "🍋"),
        (["fraise"], "🍓"),
        (["framboise", "myrtille", "fruits rouges", "cerise"], "🍒"),
        (["raisin"], "🍇"),
        (["peche", "abricot", "nectarine"], "🍑"),
        (["melon", "pasteque"], "🍈"),
        (["ananas"], "🍍"),
        (["kiwi"], "🥝"),
        (["mangue"], "🥭"),
        (["avocat"], "🥑"),
        (["tomate"], "🍅"),
        (["carotte"], "🥕"),
        (["courgette", "concombre", "cornichon"], "🥒"),
        (["aubergine"], "🍆"),
        (["poivron"], "🫑"),
        (["piment"], "🌶️"),
        (["brocoli", "chou fleur"], "🥦"),
        (["salade", "laitue", "epinard", "chou", "mache", "roquette", "poireau"], "🥬"),
        (["champignon"], "🍄"),
        (["oignon", "echalote"], "🧅"),
        (["ail "], "🧄"),
        (["mais "], "🌽"),
        (["haricot vert", "haricots verts", "petits pois", "petit pois"], "🫛"),
        (["noix", "noisette", "amande", "cacahuete", "pistache"], "🥜"),
        (["papier toilette", "essuie tout", "mouchoir"], "🧻"),
        (["lessive", "liquide vaisselle", "nettoyant", "eponge", "javel"], "🧽"),
        (["savon", "gel douche", "shampooing", "shampoing", "dentifrice", "deodorant"], "🧴"),
        (["couche", "lingette"], "👶"),
        (["croquette", "patee", "litiere"], "🐾"),
    ]

    /// Emoji du produit, ou nil si son nom ne dit rien de connu.
    static func emoji(for name: String) -> String? {
        let words = SuggestionEngine.tokens(name)
        guard !words.isEmpty else { return nil }
        let text = " " + words.joined(separator: " ") + " "
        for entry in table where entry.keys.contains(where: { text.contains(" " + $0) }) {
            return entry.emoji
        }
        return nil
    }
}

/// Initiale d'une enseigne (« E » pour E.Leclerc), à la place de son logo quand il manque.
enum ChainInitials {
    /// Familles d'enseignes : début de la clé normalisée (`Chain.key`) → 1 ou 2 lettres.
    private static let known: [String: String] = [
        "e leclerc": "E", "carrefour": "C", "my auchan": "A", "auchan": "A", "intermarche": "I", "super u": "U",
        "hyper u": "U", "u express": "U", "marche u": "U", "utile": "U", "lidl": "L", "aldi": "A", "netto": "N",
        "leader price": "LP", "geant casino": "C", "le petit casino": "C", "casino": "C", "monoprix": "M",
        "monop": "M", "franprix": "F", "spar": "S", "vival": "V", "proxi": "P", "coccinelle": "C", "cora": "C",
        "match": "M", "g20": "G", "colruyt": "C", "grand frais": "GF", "biocoop": "B", "bio c bon": "B",
        "naturalia": "N", "la vie claire": "V", "so bio": "S", "picard": "P", "chronodrive": "C", "metro": "M",
        "promocash": "P", "action": "A", "costco": "C",
    ]

    /// Les débuts les plus longs d'abord (« le petit casino » avant « casino »).
    private static let longestFirst = known.sorted { $0.key.count > $1.key.count }

    /// Initiale d'une enseigne connue (clé de `Chain.key`, ou nom), sinon nil.
    static func of(_ chain: String?) -> String? {
        guard let chain = chain?.nilIfBlank else { return nil }
        let key = Chain.normalize(chain)
        return longestFirst.first { key == $0.key || key.hasPrefix($0.key + " ") }?.value
    }
}
