import CoreLocation
import MapKit
import XCTest
@testable import Lemwincher

/// Ce qu'on fait tous les jours dans l'app : la liste, le menu, les minuteurs, la carte.
final class EverydayTests: XCTestCase {
    // MARK: Ma liste

    func testAddingABoughtProductPutsItBackToBuy() throws {
        let model = AppModel(arguments: ["-uitest"])
        model.state = PersistedState()
        let milk = Product.custom(named: "Lait")
        model.addToList(milk)
        model.addToList(milk)
        XCTAssertEqual(model.state.shoppingList.map(\.quantity), [2], "encore à acheter : un de plus")
        XCTAssertTrue(model.isInList(milk))

        let id = try XCTUnwrap(model.state.shoppingList.first?.id)
        model.checkListItem(id, amount: 1.98, storeName: "Lidl", store: nil)
        XCTAssertFalse(model.isInList(milk), "acheté : ce n'est plus à acheter")
        XCTAssertEqual(model.state.expenses.map(\.amount), [1.98])

        model.addToList(milk)
        XCTAssertTrue(model.isInList(milk))
        XCTAssertEqual(model.state.shoppingList.map(\.quantity), [1], "il en faut de nouveau un")
        XCTAssertEqual(model.state.expenses.map(\.amount), [1.98], "la dépense de l'achat précédent reste")
    }

    func testNewItemsArriveOnTop() {
        let model = AppModel(arguments: ["-uitest"])
        model.state = PersistedState()
        for name in ["Lait", "Pain", "Lait"] { model.addToList(.custom(named: name)) }
        XCTAssertEqual(model.state.shoppingList.map(\.product.name), ["Lait", "Pain"], "le dernier noté en haut")
        XCTAssertEqual(model.state.shoppingList.map(\.quantity), [2, 1])
        XCTAssertEqual(model.addIngredients(["Riz", "Pain", "Curry"]), 2)
        XCTAssertEqual(model.state.shoppingList.map(\.product.name), ["Riz", "Curry", "Lait", "Pain"])
    }

    func testQuantityOfABoughtItemFollowsInTheBudget() throws {
        let model = AppModel(arguments: ["-uitest"])
        model.state = PersistedState()
        model.addToList(.custom(named: "Yaourts"))
        let id = try XCTUnwrap(model.state.shoppingList.first?.id)
        model.checkListItem(id, amount: 1.50, storeName: "Aldi", store: nil)
        model.setQuantity(3, of: id)
        XCTAssertEqual(model.state.shoppingList.first?.quantity, 3)
        XCTAssertEqual(try XCTUnwrap(model.state.expenses.first?.amount), 4.50, accuracy: 0.001)
        model.setQuantity(0, of: id)
        XCTAssertEqual(model.state.shoppingList.first?.quantity, 1, "jamais moins d'un")
    }

    // MARK: Menu de la semaine

    func testMenuDaysFollowTheCalendar() {
        let calendar = Fixtures.paris
        // Lundi 16 novembre 2026, au soir.
        let start = Fixtures.date(2026, 11, 16, 20)
        let days = RecipeEngine.days(of: ["a", "b", "c", "d"], from: start, calendar: calendar)
        XCTAssertEqual(days.map(\.id), ["a", "b", "c", "d"])
        XCTAssertEqual(days.map { calendar.component(.day, from: $0.date) }, [16, 17, 18, 19])

        let recipe = RecipeBook.all[0]
        let menu = days.map { MenuDay(date: $0.date, recipe: recipe) }
        // Deux jours plus tard, le mercredi matin.
        let now = Fixtures.date(2026, 11, 18, 8)
        XCTAssertEqual(menu.map { $0.isPast(now: now, calendar: calendar) }, [true, true, false, false])
        XCTAssertEqual(menu.map { $0.label(now: now, calendar: calendar) }, ["Lundi", "Hier", "Ce soir", "Demain"])
    }

    func testNewMenuStartsToday() {
        let model = AppModel(arguments: ["-uitest"])
        model.setWeekMenu(Array(RecipeBook.all.filter { $0.course == .main && !$0.containsPork }.prefix(3)))
        XCTAssertEqual(model.menuDays.count, 3)
        XCTAssertEqual(model.menuDays.first?.label(), "Ce soir")
        XCTAssertFalse(model.menuDays.contains { $0.isPast() })
    }

    // MARK: Minuteurs

    func testFinishedTimersStayOneMinute() {
        let now = Fixtures.day(0)
        func timer(_ label: String, endsIn seconds: TimeInterval) -> CookingTimers.Item {
            CookingTimers.Item(id: UUID(), label: label, recipeName: "Riz", start: now.addingTimeInterval(-600),
                               end: now.addingTimeInterval(seconds))
        }
        let items = [timer("en cours", endsIn: 90), timer("fini", endsIn: -30), timer("ancien", endsIn: -200)]
        XCTAssertEqual(CookingTimers.running(items, now: now).map(\.label), ["en cours", "fini"])
        XCTAssertEqual(CookingTimers.clock(items[0].remaining(at: now)), "1:30")
        XCTAssertEqual(CookingTimers.clock(3725), "1:02:05")
    }

    // MARK: Carte

    private let capitole = CLLocationCoordinate2D(latitude: 43.6045, longitude: 1.4433)

    func testPinsNeverOverlapAndTheMostImportantStays() {
        let region = MKCoordinateRegion(center: capitole, latitudinalMeters: 2000, longitudinalMeters: 2000)
        let near = CLLocationCoordinate2D(latitude: 43.60451, longitude: 1.44331)
        let away = CLLocationCoordinate2D(latitude: 43.6105, longitude: 1.4433)
        let outside = CLLocationCoordinate2D(latitude: 43.70, longitude: 1.4433)
        let shown = MapPins.spread([("premier", capitole), ("caché", near), ("plus loin", away), ("hors carte", outside)],
                                   in: region, size: CGSize(width: 360, height: 360), pin: CGSize(width: 44, height: 44)) { $0.1 }
        XCTAssertEqual(shown.map(\.0), ["premier", "plus loin"])

        // Le magasin en bas de chez soi passe avant le repère du domicile.
        let size = CGSize(width: 360, height: 360), pin = CGSize(width: 34, height: 34)
        XCTAssertFalse(MapPins.isFree(near, among: [capitole], in: region, size: size, pin: pin))
        XCTAssertTrue(MapPins.isFree(away, among: [capitole], in: region, size: size, pin: pin))
        XCTAssertTrue(MapPins.isFree(near, among: [], in: region, size: size, pin: pin))
    }

    func testRegionContainsEveryPoint() {
        let far = CLLocationCoordinate2D(latitude: 43.6300, longitude: 1.4800)
        let region = MapPins.region(around: capitole, covering: [far], size: MapPins.cardSize)
        XCTAssertLessThan(abs(far.latitude - region.center.latitude), region.span.latitudeDelta / 2)
        XCTAssertLessThan(abs(far.longitude - region.center.longitude), region.span.longitudeDelta / 2)
        let alone = MapPins.region(around: capitole, covering: [], size: MapPins.cardSize)
        XCTAssertGreaterThan(alone.span.latitudeDelta, 0.005, "jamais collée au sol")
    }

    func testPinsOnACardAreWholeAndNeverUnderItsButton() {
        let size = MapPins.cardSize
        let region = MapPins.region(around: capitole, covering: [], size: size)
        func place(_ x: Double, _ y: Double) -> CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: region.center.latitude + region.span.latitudeDelta * (0.5 - y / size.height),
                                   longitude: region.center.longitude + region.span.longitudeDelta * (x / size.width - 0.5))
        }
        let items = [("entier", place(100, 100)), ("coupé en haut", place(200, 10)), ("coupé à droite", place(355, 60)),
                     ("sous le bouton", place(330, 180)), ("à côté du bouton", place(270, 185))]
        XCTAssertEqual(MapPins.onCard(items, in: region, pin: CGSize(width: 40, height: 40)) { $0.1 }.map(\.0),
                       ["entier", "à côté du bouton"])
        // Les magasins sur lesquels la carte est cadrée restent toujours affichés.
        let north = CLLocationCoordinate2D(latitude: 43.6245, longitude: 1.4433)
        let wide = MapPins.region(around: capitole, covering: [north], size: size)
        XCTAssertEqual(MapPins.onCard([("nord", north)], in: wide, pin: CGSize(width: 40, height: 40)) { $0.1 }.map(\.0), ["nord"])
    }

    /// La grande carte est plus haute que large : les magasins à l'est et à l'ouest doivent y être aussi.
    func testBigMapOpensOnEveryStore() throws {
        XCTAssertNil(MapPins.start(around: nil, covering: [capitole]), "sans position, la carte choisit elle-même")
        let here = CLLocation(latitude: capitole.latitude, longitude: capitole.longitude)
        let stores = [CLLocationCoordinate2D(latitude: 43.6046, longitude: 1.4800),
                      CLLocationCoordinate2D(latitude: 43.6040, longitude: 1.4100),
                      CLLocationCoordinate2D(latitude: 43.6200, longitude: 1.4433)]
        let region = try XCTUnwrap(MapPins.start(around: here, covering: stores))
        XCTAssertEqual(region.center.latitude, capitole.latitude, accuracy: 0.0001)
        for store in stores {
            XCTAssertLessThan(abs(store.latitude - region.center.latitude), region.span.latitudeDelta / 2)
            XCTAssertLessThan(abs(store.longitude - region.center.longitude), region.span.longitudeDelta / 2)
        }
        XCTAssertGreaterThan(region.span.latitudeDelta, region.span.longitudeDelta, "aux proportions de l'écran")
    }

    // MARK: Prix

    func testTheLowestRealPriceOfEachMonth() {
        let list = [Fixtures.obs(3.00, date: Fixtures.date(2026, 10, 5)),
                    Fixtures.obs(9.00, date: Fixtures.date(2026, 10, 9)),
                    Fixtures.obs(3.20, date: Fixtures.date(2026, 10, 20)),
                    Fixtures.obs(2.80, date: Fixtures.date(2026, 8, 2))]
        let lowest = PriceEngine.monthlyLowest(list, calendar: Fixtures.paris)
        XCTAssertEqual(lowest.map(\.price), [2.80, 3.00])
        XCTAssertEqual(lowest.map(\.date), [Fixtures.date(2026, 8, 2), Fixtures.date(2026, 10, 5)])
    }

    func testCombiningStores() throws {
        let eggs = ShoppingItem(product: .custom(named: "Œufs"))
        let milk = ShoppingItem(product: .custom(named: "Lait"))
        let bread = ShoppingItem(product: .custom(named: "Pain"))
        func line(_ item: ShoppingItem, _ price: Double, _ store: String) -> BasketLine {
            BasketLine(item: item, price: price, currency: "EUR", isEstimate: false, storeKey: store, storeName: store)
        }
        var result = BasketResult(stores: [
            StoreBasket(storeKey: "Aldi", storeName: "Aldi", store: nil,
                        lines: [line(eggs, 2.30, "Aldi"), line(milk, 1.00, "Aldi"), line(bread, 1.20, "Aldi")]),
        ])
        result.bestSplit = [line(eggs, 1.90, "Lidl"), line(milk, 1.00, "Aldi"), line(bread, 1.20, "Aldi")]
        XCTAssertEqual(result.splitStops.map(\.storeName), ["Aldi", "Lidl"], "le plus gros panier d'abord")
        XCTAssertEqual(try XCTUnwrap(result.splitSaving), 0.40, accuracy: 0.001)

        // Le meilleur magasin n'a pas le pain : la comparaison n'aurait pas de sens.
        result.stores[0].lines.removeLast()
        XCTAssertNil(result.splitSaving)
    }

    // MARK: Textes

    func testCurrenciesAreWrittenInWords() {
        XCTAssertEqual(Fmt.symbol("EUR"), "€")
        XCTAssertEqual(Fmt.currencyName("EUR"), "Euro (€)")
        XCTAssertEqual(Fmt.wholePrice(104, "EUR").replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " "), "104 €")
    }

    // MARK: Composer un plat

    func testDishDraft() throws {
        var draft = DishDraft()
        XCTAssertNotNil(draft.recipe(vegetarian: false))
        let vegetables = DishComposer.parts(.vegetable)
        for part in vegetables { if !draft.contains(part) { draft.toggle(part) } }
        XCTAssertEqual(draft.vegetables.count, DishDraft.maxVegetables, "quatre légumes au plus")
        let chicken = try XCTUnwrap(DishComposer.proteins.first { $0.id == "poulet" })
        XCTAssertEqual(draft.protein, chicken)
        XCTAssertNil(draft.recipe(vegetarian: true)?.protein, "pas de viande quand on mange végétarien")
        draft.toggle(chicken)
        XCTAssertNil(draft.protein, "toucher une deuxième fois retire")
    }
}

/// Chargements demandés par plusieurs écrans, et zone où chercher.
final class LoadingTests: XCTestCase {
    private final class Trace {
        var runs = 0
        var shown = ""
    }

    /// Un écran fermé en route n'interrompt pas ce qu'un autre attend, et rien n'est demandé deux fois.
    @MainActor
    func testOneLoadForEveryScreen() async {
        let load = SharedLoad()
        let trace = Trace()
        let work: @MainActor () async -> Void = {
            trace.runs += 1
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { trace.shown = "Rappels" }
        }
        let first = Task { await load.run("Haute-Garonne", work) }
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(load.isRunning)
        first.cancel()
        await load.run("Haute-Garonne", work)
        await first.value
        XCTAssertEqual(trace.runs, 1)
        XCTAssertEqual(trace.shown, "Rappels")
        XCTAssertFalse(load.isRunning)
    }

    @MainActor
    func testANewZoneReplacesTheOldOne() async {
        let load = SharedLoad()
        let trace = Trace()
        let old = Task {
            await load.run("Toulouse") {
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { trace.shown = "Toulouse" }
            }
        }
        try? await Task.sleep(for: .milliseconds(30))
        await load.run("Blagnac") { trace.shown = "Blagnac" }
        await old.value
        XCTAssertEqual(trace.shown, "Blagnac")
        XCTAssertFalse(load.isRunning)
    }

    func testTheZoneFollowsAfterOneKilometre() {
        let zone = CLLocation(latitude: 43.6045, longitude: 1.4440)
        XCTAssertTrue(LocationManager.leaves(nil, at: zone))
        XCTAssertFalse(LocationManager.leaves(zone, at: CLLocation(latitude: 43.6090, longitude: 1.4440)))
        XCTAssertTrue(LocationManager.leaves(zone, at: CLLocation(latitude: 43.6145, longitude: 1.4440)))
    }
}
