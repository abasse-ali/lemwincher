import XCTest
@testable import Lemwincher

/// Identité visuelle : emojis des produits sans photo, initiales des enseignes, icônes, format des prix, apparence.
final class VisualsTests: XCTestCase {
    func testProductEmojiFromName() {
        XCTAssertEqual(ProductEmoji.emoji(for: "Œufs"), "🥚")
        XCTAssertEqual(ProductEmoji.emoji(for: "6 œufs bio"), "🥚")
        XCTAssertEqual(ProductEmoji.emoji(for: "Bananes (1 kg)"), "🍌")
        XCTAssertEqual(ProductEmoji.emoji(for: "Pommes Gala"), "🍎")
        XCTAssertEqual(ProductEmoji.emoji(for: "Pommes de terre de consommation"), "🥔", "pas une pomme")
        XCTAssertEqual(ProductEmoji.emoji(for: "Nutella"), "🍫")
        XCTAssertEqual(ProductEmoji.emoji(for: "Petites Madeleines"), "🥐")
        XCTAssertEqual(ProductEmoji.emoji(for: "Pain au chocolat x6"), "🥐", "ni pain ni chocolat")
        XCTAssertEqual(ProductEmoji.emoji(for: "Lait demi-écrémé"), "🥛")
        XCTAssertEqual(ProductEmoji.emoji(for: "Lait de coco"), "🥥")
        XCTAssertEqual(ProductEmoji.emoji(for: "Beurre doux"), "🧈")
        XCTAssertEqual(ProductEmoji.emoji(for: "Spaghetti n°5"), "🍝")
        XCTAssertEqual(ProductEmoji.emoji(for: "Maïs doux"), "🌽")
        XCTAssertEqual(ProductEmoji.emoji(for: "Thé vert"), "🍵")
    }

    func testProductEmojiAvoidsFalseMatches() {
        XCTAssertEqual(ProductEmoji.emoji(for: "Laitue iceberg"), "🥬", "« lait » ne trouve pas « laitue »")
        XCTAssertEqual(ProductEmoji.emoji(for: "Vinaigre balsamique"), "🫒", "« vin » ne trouve pas « vinaigre »")
        XCTAssertNotEqual(ProductEmoji.emoji(for: "Tarte maison"), "🌽", "« maïs » ne trouve pas « maison »")
        XCTAssertNil(ProductEmoji.emoji(for: "Kit boba"))
        XCTAssertNil(ProductEmoji.emoji(for: "   "))
    }

    func testChainInitials() {
        XCTAssertEqual(ChainInitials.of("e leclerc"), "E")
        XCTAssertEqual(ChainInitials.of("carrefour city"), "C")
        XCTAssertEqual(ChainInitials.of("le petit casino"), "C")
        XCTAssertEqual(ChainInitials.of("grand frais"), "GF")
        XCTAssertEqual(ChainInitials.of("Aldi"), "A", "un nom d'enseigne marche aussi")
        XCTAssertNil(ChainInitials.of("epicerie du coin"))
        XCTAssertNil(ChainInitials.of("lidlfoo"), "le début doit être un mot entier")
        XCTAssertNil(ChainInitials.of(nil))

        // Chaque magasin reconnu par Chain.key retrouve son initiale.
        let store = Fixtures.store("NODE:1", name: "Super U Toulouse", brand: "Super U")
        XCTAssertEqual(ChainInitials.of(store.chainKey), "U")
    }

    /// Un nom de symbole mal écrit n'affiche rien, sans erreur.
    func testRayonIconsExist() {
        for rayon in Rayon.all {
            XCTAssertNotNil(UIImage(systemName: rayon.icon), "\(rayon.name) : \(rayon.icon)")
        }
    }

    func testPricesUseFrenchFormat() {
        let text = Fmt.price(2.35, "EUR")
        XCTAssertTrue(text.hasPrefix("2,35"), text)
        XCTAssertTrue(text.hasSuffix("€"), text)
        XCTAssertTrue(Fmt.price(1500, "EUR").contains("500,00"), Fmt.price(1500, "EUR"))
        XCTAssertEqual(Fmt.amount(4.5), "4,50")
        XCTAssertEqual(Fmt.count(10_000).filter(\.isNumber), "10000")
        XCTAssertFalse(Fmt.count(10_000).contains(","), "« 10 000 », pas « 10,000 »")
    }

    func testAppearanceSetting() throws {
        XCTAssertEqual(AppSettings().appearance, .system)
        var settings = AppSettings()
        settings.appearance = .dark
        let restored = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(restored.appearance, .dark)
        let old = try JSONDecoder().decode(AppSettings.self, from: Fixtures.json(#"{"radiusKm": 5}"#))
        XCTAssertEqual(old.appearance, .system, "ancienne sauvegarde : comme l'iPhone")
        XCTAssertEqual(AppAppearance.allCases.map(\.label), ["Comme l'iPhone", "Clair", "Sombre"])
    }
}
