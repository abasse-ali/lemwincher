import XCTest

/// Parcours de l'app sur simulateur avec des données de démonstration (domicile : Capitole, Toulouse).
/// Un parcours par onglet : ils se lancent séparément, donc en même temps. Chaque écran est photographié.
final class LemwincherUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        // Alertes du simulateur lui-même (pas de l'app, qui ne demande rien en mode test) : on les ferme.
        addUIInterruptionMonitor(withDescription: "Alerte système") { alert in
            for label in ["Autoriser une fois", "Allow Once", "OK", "Plus tard", "Not Now", "Fermer", "Close",
                          "Annuler", "Cancel"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            if alert.buttons.count > 0 {
                alert.buttons.element(boundBy: 0).tap()
                return true
            }
            return false
        }
    }

    // MARK: Parcours

    func testOnboarding() {
        launch(["-onboarding"])
        let start = element("onboardingNext")
        XCTAssertTrue(start.waitForExistence(timeout: 30))
        sleep(1)
        snapshot("00-bienvenue")
        // Un toucher suffit ; un deuxième essai si une alerte du simulateur l'a mangé.
        for _ in 0..<2 where start.exists {
            start.tap()
            sleep(3)
        }
        XCTAssertTrue(tabBar("Autour de moi").waitForExistence(timeout: 10), "la page de bienvenue se ferme")
        snapshot("00b-premiere-ouverture")
    }

    func testNewVersionNotice() {
        launch(["-nouvelle-version"])
        XCTAssertTrue(element("storesMap").waitForExistence(timeout: 30))
        sleep(6)
        snapshot("01-nouvelle-version")
        tap("settingsButton")
        sleep(1)
        snapshot("70-reglages")
        tap("installationLink")
        sleep(1)
        snapshot("71-installation")
        app.swipeUp()
        sleep(1)
        snapshot("71b-installation-suite")
    }

    func testAround() {
        launch()
        XCTAssertTrue(element("storesMap").waitForExistence(timeout: 30))
        // Magasins, carburants, enseignes et promos arrivent en même temps.
        _ = element("promoCard").waitForExistence(timeout: 60)
        sleep(8)
        snapshot("10-autour-de-moi")

        if tap("storesMap") {
            sleep(6)
            snapshot("11-carte")
            // Toucher un magasin : fiche rapide avec « Rayons et prix sur le site ».
            let markers = app.maps.firstMatch.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS[c] 'Carrefour' OR label CONTAINS[c] 'Aldi' OR label CONTAINS[c] 'Monoprix' OR label CONTAINS[c] 'Lidl'"))
            if markers.firstMatch.waitForExistence(timeout: 10),
               let marker = markers.allElementsBoundByIndex.first(where: { $0.isHittable }) {
                marker.tap()
                if element("storeQuickDetail").waitForExistence(timeout: 5) {
                    sleep(1)
                    snapshot("11b-carte-fiche-rapide")
                    tap("closeQuickSheet", optional: true)
                    sleep(1)
                }
            } else {
                dump("11-reperes")
                XCTFail("la grande carte s'ouvre sans magasin")
            }
            goBack()
        }

        if tap("fuelLink") {
            _ = element("fuelStationFirst").waitForExistence(timeout: 40)
            sleep(3)
            snapshot("12-carburants")
            if tap("fuelMap", optional: true) {
                sleep(6)
                snapshot("12a-carte-stations")
                goBack()
            }
            if tap("fuelStationFirst", optional: true) {
                sleep(2)
                snapshot("12b-station")
                goBack()
            }
            goBack()
        }
        if tap("allPromosLink", timeout: 20, optional: true) {
            sleep(2)
            snapshot("13-promos")
            goBack()
        }
        if tap("chainRankingLink", timeout: 20, optional: true) {
            sleep(2)
            snapshot("14-enseignes")
            goBack()
        }

        XCTAssertNotNil(find("storeRow", timeout: 30), "des magasins autour du Capitole")
        snapshot("15-magasins")
        if tap("storeRow") {
            sleep(5)
            snapshot("16-magasin")
            app.swipeUp()
            sleep(1)
            snapshot("16b-magasin-suite")
            goBack()
        }

        // Recherche d'un supermarché (magasins connus, puis Plans).
        let search = app.searchFields.firstMatch
        backToTop(search)
        if search.exists && search.isHittable {
            search.tap()
            search.typeText("carrefour\n")
            sleep(5)
            snapshot("17-recherche-magasins")
            dismissSearch()
        }
    }

    func testProducts() {
        launch()
        openTab("Produits")
        sleep(8)
        snapshot("20-produits")
        app.swipeUp()
        sleep(1)
        snapshot("20b-produits-suite")
        backToTop(element("scanTile"))

        if tap("rayon-en:dairies") {
            sleep(10)
            snapshot("21-rayon-produits-laitiers")
            XCTAssertFalse(app.buttons["Réessayer"].firstMatch.exists, "le rayon montre des produits")
            let cheapest = app.buttons["Moins chers"].firstMatch
            if cheapest.waitForExistence(timeout: 5) {
                cheapest.tap()
                sleep(1)
                snapshot("21a-rayon-chargement")
                sleep(10)
                snapshot("21b-rayon-moins-chers")
            }
            goBack()
        }
        if tap("recentProduct") {
            sleep(12)
            snapshot("22-produit")
            app.swipeUp()
            sleep(1)
            snapshot("22b-produit-suite")
            app.swipeUp()
            sleep(1)
            snapshot("22c-produit-fin")
            goBack()
        }
        if tap("recallsLink") {
            sleep(6)
            snapshot("23-rappels")
            goBack()
        }

        // Comparer le rapport quantité/prix : 10 steaks à 7,99 € ou 2 steaks à 3,99 € ?
        backToTop(element("compareLink"))
        if tap("compareLink") {
            sleep(1)
            snapshot("24-comparer")
            addCompareEntry(name: "10 steaks hachés surgelés", price: "7.99", shot: "24b-comparer-saisie")
            addCompareEntry(name: "2 steaks hachés", price: "3.99")
            sleep(1)
            snapshot("24c-comparer-steaks")
            let query = app.textFields["compareQuery"]
            if query.waitForExistence(timeout: 3) {
                query.tap()
                query.typeText("lait\n")
                sleep(12)
                snapshot("24d-comparer-lait")
            }
            goBack()
        }

        // En dernier : la recherche laisse un clavier et un champ ouverts.
        let search = app.searchFields.firstMatch
        backToTop(search)
        if search.waitForExistence(timeout: 5) {
            search.tap()
            search.typeText("yaourt nature\n")
            sleep(12)
            snapshot("25-recherche")
            XCTAssertFalse(app.buttons["Réessayer"].firstMatch.exists, "le catalogue répond à la recherche")
        }
    }

    func testShoppingList() {
        launch()
        openTab("Ma liste")
        let field = app.textFields["quickAddField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        // Le clavier reste ouvert pour noter l'article suivant ; « OK » sans rien écrire le ferme.
        field.typeText("Pommes Gala\n")
        XCTAssertTrue(app.staticTexts["Pommes Gala"].waitForExistence(timeout: 15), "produit ajouté à la liste")
        snapshot("30-ajout-rapide")
        field.typeText("\n")
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "le clavier se ferme")
        sleep(15)
        snapshot("31-ma-liste")

        // Un article se déplie : les vrais produits en dessous, avec leur prix.
        let eggs = app.staticTexts["Œufs"].firstMatch
        if eggs.waitForExistence(timeout: 5) {
            eggs.tap()
            // Pas de requête d'accessibilité pendant le chargement des prix (lente sur les Mac de GitHub).
            sleep(20)
            snapshot("32-oeufs-deplies")
            let sort = element("suggestionSort")
            if sort.exists && sort.isHittable {
                sort.tap()
                let option = app.buttons["Rapport quantité/prix"].firstMatch
                if option.waitForExistence(timeout: 3) {
                    option.tap()
                    sleep(2)
                    snapshot("32b-tri-quantite-prix")
                } else {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
                }
            }
            if tap("suggestion", optional: true) {
                sleep(1)
                snapshot("32c-oeufs-choisis")
            }
            eggs.tap()
            sleep(1)
        }

        // Acheté = dépense du mois. « Œufs » (prix connu) : la case, dépense directe.
        markBought("Œufs", amount: nil, swipe: false)
        // « Pommes Gala » (aucun prix connu) : glisser vers la droite ; l'app demande le montant payé.
        markBought("Pommes Gala", amount: "2,40", swipe: true)
        sleep(1)
        snapshot("33-articles-achetes")
        app.swipeUp()
        sleep(1)
        snapshot("34-ou-faire-mes-courses")
        app.swipeUp()
        sleep(1)
        snapshot("34b-en-combinant")
    }

    func testBudget() {
        launch()
        openTab("Budget")
        sleep(2)
        snapshot("40-budget")
        if tap("addExpenseButton") {
            let amount = app.textFields["expenseAmount"]
            XCTAssertTrue(amount.waitForExistence(timeout: 5))
            // Le montant est déjà prêt à être écrit.
            sleep(1)
            if !app.keyboards.firstMatch.exists { amount.tap() }
            amount.typeText("18.60")
            sleep(1)
            snapshot("41-nouvelle-depense")
            let save = app.navigationBars.buttons["Enregistrer"].firstMatch
            if save.exists { save.tap() }
            sleep(2)
            // Alerte « 80 % du budget atteint » éventuelle.
            let ok = app.alerts.buttons["OK"].firstMatch
            if ok.waitForExistence(timeout: 2) {
                snapshot("41b-alerte-budget")
                ok.tap()
            }
            sleep(1)
            snapshot("42-budget-apres-depense")
        }
        app.swipeUp()
        sleep(1)
        snapshot("43-budget-suite")
        if tap("myPricesLink") {
            sleep(2)
            snapshot("44-mes-prix")
            // Un relevé ouvre la fiche du produit, qui doit rester ouverte (elle revenait en arrière).
            let entry = app.staticTexts["Nutella"].firstMatch
            if entry.waitForExistence(timeout: 3) && entry.isHittable {
                entry.tap()
                sleep(5)
                snapshot("44b-mes-prix-produit")
                XCTAssertTrue(app.navigationBars["Comparatif"].exists, "la fiche du produit reste ouverte")
            }
        }
    }

    func testRecipes() {
        launch()
        openTab("Recettes")
        sleep(2)
        snapshot("50-recettes")
        app.swipeUp()
        sleep(1)
        snapshot("50b-recettes-liste")

        // Une recette, puis le mode cuisine.
        if tap("recipeCard") {
            sleep(1)
            snapshot("51-recette")
            // Pas de glissement vers le bas ici : la recette, ouverte en zoom, se refermerait.
            if tap("startCooking") {
                sleep(1)
                snapshot("52-cuisine-preparation")
                cookUntilTimer()
                app.buttons["Fermer le mode cuisine"].firstMatch.tap()
                sleep(1)
            }
            app.swipeUp()
            sleep(1)
            snapshot("51b-recette-suite")
            goBack()
        }

        // Composer un plat.
        if tapSegment("Composer") {
            snapshot("53-composer")
            tap("surpriseDish")
            sleep(1)
            snapshot("53b-composer-surprise")
            if tap("composedDish") {
                sleep(1)
                snapshot("53c-plat-compose")
                goBack()
            }
        }

        // Menu de la semaine et ses courses.
        if tapSegment("Menu") {
            tap("generateMenu")
            sleep(1)
            app.swipeDown()
            sleep(1)
            snapshot("54-menu-semaine")
            tap("addWeekShopping")
            sleep(1)
            snapshot("54b-menu-courses")
        }
        if tapSegment("Idées") { writeMyRecipe() }
    }

    func testSettings() {
        launch()
        XCTAssertTrue(element("storesMap").waitForExistence(timeout: 30))
        tap("settingsButton")
        for (row, name) in [("Zone", "72-zone"), ("Magasins favoris", "73-magasins-favoris"),
                            ("Alimentation et cuisine", "74-cuisine"), ("Notifications", "74b-notifications"),
                            ("Sauvegarde", "75-sauvegarde"),
                            ("Partager mes prix", "76-partager"), ("D'où viennent les données", "77-sources"),
                            ("Journal de l'app", "78-journal")] {
            let line = app.staticTexts[row].firstMatch
            if !line.waitForExistence(timeout: 5) || !line.isHittable { reveal(line) }
            guard line.exists, line.isHittable else {
                XCTFail("« \(row) » introuvable")
                continue
            }
            line.tap()
            sleep(2)
            snapshot(name)
            goBack()
        }
        for _ in 0..<3 { app.swipeUp(velocity: .fast) }
        sleep(1)
        snapshot("79-reglages-bas")
        tap("closeSettings")
        XCTAssertTrue(tabBar("Autour de moi").waitForExistence(timeout: 5))
    }

    /// Dépend du vrai site aldi.fr : lecture des prix d'un rayon depuis « Ma liste », puis rayon suivi.
    func testSiteCapture() {
        launch()
        openTab("Ma liste")
        sleep(3)
        let eggs = app.staticTexts["Œufs"].firstMatch
        guard eggs.waitForExistence(timeout: 10) else { return XCTFail("« Œufs » absent de la liste") }
        eggs.tap()
        sleep(20)
        let open = element("captureFromSite")
        reveal(open, swipes: 15)
        guard tap("captureFromSite") else { return }
        // Aldi est en bout de barre : on passe par le menu du titre.
        guard tap("sitePicker") else { return }
        let aldi = app.buttons.matching(NSPredicate(format: "label == 'Aldi' AND identifier != 'site-aldi'")).firstMatch
        guard aldi.waitForExistence(timeout: 5) else { return dump("60-menu-sites") }
        aldi.tap()
        // Pas de requête pendant le chargement de la page (arbre d'accessibilité du site très lourd).
        sleep(25)
        snapshot("60-site-aldi")
        guard tap("capturePrices", timeout: 10) else { return }
        sleep(2)
        snapshot("60b-lecture-des-prix")
        _ = app.navigationBars["Prix lus"].waitForExistence(timeout: 100)
        sleep(1)
        snapshot("61-prix-captures")
        let add = app.navigationBars.buttons["Ajouter"].firstMatch
        guard add.waitForExistence(timeout: 5), add.isEnabled else { return }
        add.tap()
        sleep(3)
        snapshot("62-liste-avec-prix-aldi")

        // Le rayon lu est gardé en mémoire (« Mes rayons en ligne », onglet Produits) et se met à jour.
        openTab("Produits")
        let tracked = element("trackedPageRow")
        reveal(tracked, swipes: 10)
        snapshot("63-rayons-en-ligne")
        if tap("trackedPageRow", optional: true) {
            sleep(1)
            snapshot("63b-rayon-suivi")
        }
    }

    // MARK: Gestes composés

    /// « Comparer » : note un produit vu en magasin (nom et prix).
    private func addCompareEntry(name: String, price: String, shot: String? = nil) {
        guard tap("compareAddManual") else { return }
        let nameField = app.textFields["compareName"]
        guard nameField.waitForExistence(timeout: 5) else { return }
        nameField.tap()
        nameField.typeText(name)
        let priceField = app.textFields["comparePrice"]
        if priceField.exists {
            priceField.tap()
            priceField.typeText(price)
        }
        sleep(1)
        if let shot { snapshot(shot) }
        let save = element("compareSave")
        if save.exists && save.isEnabled { save.tap() }
        sleep(1)
    }

    /// Passe un article en « acheté » (case à cocher, ou glissement vers la droite puis « Acheté »)
    /// et répond à la question du montant si elle vient.
    private func markBought(_ name: String, amount: String?, swipe: Bool) {
        let label = app.staticTexts[name].firstMatch
        guard label.waitForExistence(timeout: 5) else { return }
        if !label.isHittable { reveal(label) }
        var done = false
        if swipe {
            label.swipeRight()
            let bought = app.buttons["Acheté"].firstMatch
            if bought.waitForExistence(timeout: 3) {
                bought.tap()
                done = true
            } else {
                dump("33-glisser-sans-effet")
            }
        }
        if !done {
            // La case de la même ligne que le nom de l'article.
            let boxes = app.buttons.matching(NSPredicate(format: "label == %@", "Cocher : acheté")).allElementsBoundByIndex
            guard let box = boxes.min(by: { abs($0.frame.midY - label.frame.midY) < abs($1.frame.midY - label.frame.midY) }) else {
                return dump("33-case-introuvable")
            }
            box.tap()
        }
        let field = app.alerts.firstMatch.textFields.firstMatch
        if field.waitForExistence(timeout: 3) {
            field.typeText(amount ?? "1")
            snapshot("33-prix-paye")
            app.alerts.firstMatch.buttons["Ajouter au budget"].tap()
        }
        sleep(1)
    }

    /// Avance dans la recette jusqu'à une étape avec un minuteur (« … 5 min … ») et le lance.
    private func cookUntilTimer() {
        for step in 1...4 {
            guard tap("cookingNext") else { return }
            if step == 1 { snapshot("52b-cuisine-etape") }
            let timer = element("startTimer")
            if timer.exists && timer.isHittable {
                timer.tap()
                sleep(3)
                snapshot("52c-cuisine-minuteur")
                return
            }
        }
    }

    /// « + » › « Coller une recette » › texte › « Remplir » › « Enregistrer » : la recette s'ouvre.
    private func writeMyRecipe() {
        guard tap("newMyRecipe") else { return }
        snapshot("55-nouvelle-recette")
        guard tap("importRecipeText") else { return }
        let field = app.textViews["importRecipeTextField"].firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap()
            field.typeText("Pâtes au thon et à la crème\nPour 2 personnes\nPréparation : 15 min\n"
                + "Ingrédients\n200 g de pâtes\n1 boîte de thon\n20 cl de crème fraîche\n1 oignon\nSel, poivre\n"
                + "Préparation\n1. Faites cuire les pâtes 10 min dans l'eau bouillante salée.\n"
                + "2. Faites revenir l'oignon émincé, ajoutez le thon et la crème.\n"
                + "3. Mélangez avec les pâtes égouttées et servez.")
            sleep(1)
            snapshot("55b-recette-collee")
        }
        tap("applyImport")
        sleep(1)
        snapshot("55c-recette-remplie")
        let save = element("saveMyRecipe")
        guard save.waitForExistence(timeout: 3), save.isEnabled else {
            return XCTFail("la recette collée ne peut pas être enregistrée")
        }
        save.tap()
        sleep(3)
        snapshot("55d-ma-recette")
        goBack()
        snapshot("55e-mes-recettes")
    }

    // MARK: Outils

    private func launch(_ extra: [String] = []) {
        app.launchArguments = ["-uitest"] + extra
        app.launch()
    }

    /// Capture jointe au rapport de test + copiée sur le Mac (dossier ~/lemwincher-screenshots).
    private func snapshot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = hostFolder { try? screenshot.pngRepresentation.write(to: folder.appendingPathComponent(name + ".png")) }
    }

    /// Arborescence de l'écran en texte, pour comprendre un élément introuvable.
    private func dump(_ name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = hostFolder else { return }
        try? app.debugDescription.write(to: folder.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
    }

    private var hostFolder: URL? {
        guard let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] else { return nil }
        let folder = URL(fileURLWithPath: home).appendingPathComponent("lemwincher-screenshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Touche un élément, après l'avoir fait apparaître s'il est plus bas. S'il manque : l'écran est gardé en texte,
    /// et le parcours échoue (sauf `optional` : ce qui dépend d'un site ou d'un serveur).
    @discardableResult
    private func tap(_ identifier: String, timeout: TimeInterval = 8, optional: Bool = false) -> Bool {
        guard let target = find(identifier, timeout: timeout) else {
            snapshot("introuvable-\(identifier)")
            dump("introuvable-\(identifier)")
            if !optional { XCTFail("« \(identifier) » introuvable") }
            return false
        }
        target.tap()
        sleep(1)
        return true
    }

    /// Cherche un élément touchable là où l'on est, puis plus bas, puis plus haut dans la page.
    private func find(_ identifier: String, timeout: TimeInterval) -> XCUIElement? {
        let first = element(identifier)
        _ = first.waitForExistence(timeout: timeout)
        if let found = touchable(identifier) { return found }
        reveal(first)
        if let found = touchable(identifier) { return found }
        backToTop(first)
        return touchable(identifier)
    }

    /// Un même identifiant peut servir deux fois dans une page : le premier qu'on peut toucher.
    private func touchable(_ identifier: String) -> XCUIElement? {
        app.descendants(matching: .any).matching(identifier: identifier).allElementsBoundByIndex.first { $0.isHittable }
    }

    private func tapSegment(_ label: String) -> Bool {
        let segment = app.segmentedControls.buttons[label].firstMatch
        guard segment.waitForExistence(timeout: 5) else {
            XCTFail("« \(label) » introuvable")
            return false
        }
        segment.tap()
        sleep(1)
        return true
    }

    private func tabBar(_ label: String) -> XCUIElement { app.tabBars.buttons[label].firstMatch }

    /// Change d'onglet. Toucher par coordonnées et nouvel essai : une alerte du simulateur pendant le toucher
    /// ne fait pas échouer le parcours (« element is no longer valid after interruption handling »).
    private func openTab(_ label: String) {
        let button = tabBar(label)
        XCTAssertTrue(button.waitForExistence(timeout: 30), "onglet \(label)")
        for _ in 0..<3 {
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            sleep(1)
            if button.isSelected { return }
        }
    }

    /// Ferme la recherche : le rond ✕ en verre, sinon vide le champ.
    private func dismissSearch() {
        for label in ["Annuler", "Cancel", "Fermer", "Close", "Effacer la recherche"] {
            let button = app.buttons[label].firstMatch
            if button.exists && button.isHittable {
                button.tap()
                sleep(1)
                return
            }
        }
    }

    /// Revient à l'écran précédent : bouton retour, sinon glissement depuis le bord gauche.
    private func goBack() {
        for back in [app.navigationBars.buttons["BackButton"], app.navigationBars.buttons["Retour"],
                     app.navigationBars.buttons["Back"]] where back.firstMatch.exists && back.firstMatch.isHittable {
            back.firstMatch.tap()
            sleep(1)
            return
        }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        sleep(1)
    }

    /// Descend doucement jusqu'à ce que l'élément soit visible et touchable.
    private func reveal(_ element: XCUIElement, swipes: Int = 8) {
        var count = 0
        while (!element.exists || !element.isHittable) && count < swipes {
            app.swipeUp(velocity: .slow)
            count += 1
        }
    }

    /// Remonte jusqu'à ce que l'élément soit visible et touchable.
    private func backToTop(_ element: XCUIElement, swipes: Int = 8) {
        var count = 0
        while (!element.exists || !element.isHittable) && count < swipes {
            app.swipeDown()
            count += 1
        }
        sleep(1)
    }
}
