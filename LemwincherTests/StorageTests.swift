import XCTest
@testable import Lemwincher

/// Les données de l'app : jamais perdues, même si le fichier est abîmé ou illisible pour l'instant.
final class StorageTests: XCTestCase {
    private var folder: URL!
    private var storage: Storage { Storage(folder: folder) }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func sample(_ name: String) -> PersistedState {
        var state = PersistedState()
        state.shoppingList = [ShoppingItem(product: .custom(named: name))]
        return state
    }

    private func names(_ reading: Storage.Reading) -> [String]? {
        guard case .found(let state, _) = reading else { return nil }
        return state.shoppingList.map(\.product.name)
    }

    func testNothingAtFirst() {
        guard case .nothing = storage.read() else { return XCTFail("rien n'est encore enregistré") }
    }

    func testWhatIsWrittenIsReadBackAndCopied() throws {
        try storage.write(sample("Lait"))
        guard case .found(let state, let repaired) = storage.read() else { return XCTFail("données introuvables") }
        XCTAssertEqual(state.shoppingList.map(\.product.name), ["Lait"])
        XCTAssertFalse(repaired)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.copy.path), "la lecture garde une copie de secours")
    }

    func testDamagedFileIsReplacedByTheCopyAndKeptAside() throws {
        try storage.write(sample("Lait"))
        _ = storage.read()
        try Data("{ abîmé".utf8).write(to: storage.file)
        guard case .found(let state, let repaired) = storage.read() else { return XCTFail("la copie n'a pas servi") }
        XCTAssertEqual(state.shoppingList.map(\.product.name), ["Lait"])
        XCTAssertTrue(repaired)
        XCTAssertEqual(try Data(contentsOf: storage.damaged), Data("{ abîmé".utf8), "le fichier abîmé n'est pas effacé")
    }

    func testCopyIsRefreshedOncePerDay() throws {
        try storage.write(sample("Lait"))
        _ = storage.read()
        try storage.write(sample("Œufs"))
        _ = storage.read()
        let copy = Storage(folder: folder.appendingPathComponent("copie"))
        try FileManager.default.createDirectory(at: copy.folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: storage.copy, to: copy.file)
        XCTAssertEqual(names(copy.read()), ["Lait"], "pas refaite à chaque ouverture")

        _ = storage.read(now: Date().addingTimeInterval(26 * 3600))
        try FileManager.default.removeItem(at: copy.file)
        try FileManager.default.copyItem(at: storage.copy, to: copy.file)
        XCTAssertEqual(names(copy.read()), ["Œufs"], "refaite le lendemain")
    }

    /// Un fichier présent mais que l'iPhone ne donne pas (ici, un dossier à sa place) : surtout ne pas repartir de zéro.
    func testUnreadableFileIsNotTreatedAsEmpty() throws {
        try FileManager.default.createDirectory(at: storage.file, withIntermediateDirectories: false)
        guard case .unavailable = storage.read() else { return XCTFail("illisible n'est pas vide") }
    }

    /// Une ligne que cette version ne comprend pas ne fait pas perdre les autres.
    func testOneUnreadableEntryDoesNotEmptyTheList() throws {
        let json = #"{"weekMenu": ["omelette-champignons", 12, "ratatouille"], "favoriteRecipes": [{"id": 1}, "taboule"]}"#
        let state = try JSONDecoder().decode(PersistedState.self, from: Data(json.utf8))
        XCTAssertEqual(state.weekMenu, ["omelette-champignons", "ratatouille"])
        XCTAssertEqual(state.favoriteRecipes, ["taboule"])
        XCTAssertNil(state.weekMenuStart)
    }

    // MARK: Sauvegarde reprise sur un autre iPhone

    func testBackupBringsBackSettingsRecipesAndMenu() {
        var saved = PersistedState()
        saved.settings.budgetAmount = 240
        saved.settings.radiusKm = 12
        saved.settings.noPork = false
        saved.favoriteRecipes = ["taboule", "ratatouille"]
        saved.weekMenu = ["taboule"]
        saved.weekMenuStart = Fixtures.day(3)

        var phone = PersistedState()
        phone.settings.radiusKm = 3
        phone.favoriteRecipes = ["ratatouille"]
        _ = Backup.merge(saved, into: &phone)

        XCTAssertEqual(phone.settings.budgetAmount, 240, "réglage encore d'origine : celui de la sauvegarde")
        XCTAssertFalse(phone.settings.noPork)
        XCTAssertEqual(phone.settings.radiusKm, 3, "déjà changé sur cet iPhone : gardé")
        XCTAssertEqual(phone.favoriteRecipes, ["ratatouille", "taboule"], "sans doublon")
        XCTAssertEqual(phone.weekMenu, ["taboule"])
        XCTAssertEqual(phone.weekMenuStart, Fixtures.day(3))
    }
}
