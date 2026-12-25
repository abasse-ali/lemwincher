import SwiftUI
import WebKit
import Combine

/// Navigateur de l'app, avec la lecture des prix : il garde la page web et reçoit l'avancement
/// de la lecture (« 156 produits lus ») envoyé par le script.
final class CaptureSession: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    let webView: WKWebView
    @Published var running = false
    @Published var count = 0
    /// Produits affichés sans prix sur la page lue (indisponibles, prix en magasin…).
    @Published var withoutPrice: [String] = []

    /// `viewport` : taille de la page pour une lecture invisible (mise à jour automatique des rayons suivis).
    /// `siteStore` : le magasin dont on utilise la mémoire du site (son drive choisi) ; sinon la mémoire commune.
    init(viewport: CGRect = .zero, siteStore: Store? = nil) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = SiteData.store(for: siteStore)
        // Intermédiaire « faible » : sinon la page web garderait la session en vie (et inversement).
        let relay = WeakScriptRelay()
        configuration.userContentController.add(relay, name: "lemwincher")
        webView = WKWebView(frame: viewport, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        super.init()
        relay.target = self
    }

    // MARK: Lecture invisible d'une page (rayons suivis)

    /// Hors de toute fenêtre, iOS n'affiche pas la page : les sites qui chargent produits et prix « en arrivant
    /// à l'écran » n'y chargeraient rien. La page est donc posée derrière l'interface (couverte par l'app),
    /// presque transparente et sans toucher, le temps de la lecture.
    @MainActor
    func attachBehindInterface() {
        guard webView.window == nil,
              let window = UIApplication.shared.connectedScenes
                  .compactMap({ $0 as? UIWindowScene })
                  .flatMap(\.windows)
                  .first(where: \.isKeyWindow) else { return }
        webView.alpha = 0.01
        webView.isUserInteractionEnabled = false
        window.insertSubview(webView, at: 0)
    }

    @MainActor
    func detachFromInterface() {
        webView.removeFromSuperview()
    }

    private var loadCompletion: ((Bool) -> Void)?

    /// Charge une page sans l'afficher ; `completion` une seule fois (chargée, échec ou 30 s écoulées).
    func load(_ url: URL, completion: @escaping (Bool) -> Void) {
        loadCompletion = completion
        webView.navigationDelegate = self
        webView.load(URLRequest(url: url))
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            self?.finishLoad(false)
        }
    }

    private func finishLoad(_ ok: Bool) {
        guard let completion = loadCompletion else { return }
        loadCompletion = nil
        completion(ok)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoad(true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadFailed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadFailed(error)
    }

    /// Un site qui redirige annule son premier chargement : ce n'est pas un échec, la bonne page arrive.
    private func loadFailed(_ error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        finishLoad(false)
    }

    /// Charge la page, laisse le site afficher ses produits (3 s), puis lit tout ce qu'elle contient, en une minute.
    /// `until` (app fermée) : l'heure à laquelle iOS reprend la main ; ce qui a été lu est rendu juste avant.
    @MainActor
    func capture(url: URL, until end: Date? = nil) async -> String {
        await withTaskCancellationHandler {
            await read(url, until: end)
        } onCancel: {
            // App ouverte, une lecture commencée va au bout.
            if end != nil { Task { @MainActor in self.giveUp() } }
        }
    }

    @MainActor
    private func read(_ url: URL, until end: Date?) async -> String {
        let opened = await withCheckedContinuation { continuation in
            load(url) { continuation.resume(returning: $0) }
        }
        guard opened else { return "[]" }
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { continuation.resume() }
        }
        // Cinq secondes de marge pour rendre ce qui a été lu.
        let seconds = end.map { min(60, $0.timeIntervalSinceNow - 5) } ?? 60
        guard seconds > 1, !gaveUp else { return "[]" }
        return await withCheckedContinuation { continuation in
            start(script: DriveCaptureParser.captureScript(maxMs: Int(seconds * 1000))) { continuation.resume(returning: $0) }
            if end != nil { stayAwake(for: seconds) }
        }
    }

    /// App fermée, iOS endort la page dès qu'on ne lui demande plus rien : une question par seconde la garde éveillée,
    /// puis on lui demande ce qu'elle a lu.
    @MainActor
    private func stayAwake(for seconds: Double) {
        let current = token
        let end = Date().addingTimeInterval(seconds)
        Task { [weak self] in
            var stopped = false
            while let self, self.token == current, self.running {
                if !stopped && Date() >= end {
                    stopped = true
                    self.stop()
                }
                self.webView.evaluateJavaScript("0") { _, _ in }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var gaveUp = false

    /// iOS reprend la main : la lecture s'arrête là.
    @MainActor
    private func giveUp() {
        gaveUp = true
        webView.stopLoading()
        finishLoad(false)
        onDone?("[]")
    }

    /// Lecture en cours : identifiant (une réponse tardive d'une lecture précédente est ignorée) et suite.
    private var token = 0
    private var onDone: ((String) -> Void)?

    /// Lance la lecture complète. Le script renvoie le résultat par message (« done ») :
    /// `evaluateJavaScript` ne sait pas attendre une promesse, et `callAsyncJavaScript` a besoin d'une
    /// bibliothèque Swift absente d'iOS 17 / 18 (l'app ne démarrait plus).
    func start(script: String, completion: @escaping (String) -> Void) {
        token += 1
        let current = token
        count = 0
        withoutPrice = []
        running = true
        onDone = { [weak self] json in
            guard let self, self.token == current, self.running else { return }
            self.running = false
            completion(json)
        }
        webView.evaluateJavaScript(script) { [weak self] _, error in
            if error != nil { self?.onDone?("[]") }
        }
        // Filet de sécurité : la page a pu changer pendant la lecture (le script ne répondrait jamais).
        // (lecture de la page jusqu'à 2 min, puis 30 s de pages suivantes).
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in
            guard let self, self.token == current, self.running else { return }
            self.collectPartial()
        }
    }

    /// Arrête la lecture : le script rend ce qu'il a déjà lu (sinon on le lui demande).
    func stop() {
        webView.evaluateJavaScript("window.__lemwincherStop = true;")
        let current = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.token == current, self.running else { return }
            self.collectPartial()
        }
    }

    private func collectPartial() {
        webView.evaluateJavaScript("JSON.stringify(window.__lemwincherOut || [])") { [weak self] result, _ in
            self?.onDone?(result as? String ?? "[]")
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if let count = body["count"] as? Int {
            DispatchQueue.main.async { self.count = count }
        }
        if let json = body["done"] as? String {
            let names = (body["noPrice"] as? [Any])?.compactMap { ($0 as? String)?.nilIfBlank } ?? []
            DispatchQueue.main.async {
                self.withoutPrice = Array(names.prefix(50))
                self.onDone?(json)
            }
        }
    }

    /// Structure de la page autour des premiers prix (pour le journal, quand presque rien n'a été lu).
    func describePage(completion: @escaping (String?) -> Void) {
        webView.evaluateJavaScript(DriveCaptureParser.structureScript) { result, _ in
            completion((result as? String)?.nilIfBlank)
        }
    }
}

private final class WeakScriptRelay: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

/// Navigateur intégré sur le site d'une enseigne (ou d'un magasin) : on y parcourt les rayons ou on cherche
/// un produit, puis l'app lit TOUS les produits et leurs prix (« Voir plus » et pages suivantes compris).
struct DriveCaptureView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let query: String
    /// Page à ouvrir d'abord (les rayons de l'enseigne, le site du magasin) plutôt que la recherche.
    let startURL: URL?
    /// Magasin d'où l'on vient (carte, fiche) : proposé d'office pour enregistrer les prix.
    let store: Store?
    /// Site propre d'un magasin (hors enseignes connues), ajouté en tête de la barre.
    let customSite: DriveSite?

    @State private var site: DriveSite
    /// Magasin dont la mémoire du site est utilisée (son drive choisi, sa connexion).
    private let dataOwner: Store?
    @StateObject private var session: CaptureSession
    @State private var didLoad = false
    /// Prix lus sur la page, transmis tels quels à la feuille de vérification
    /// (avec `sheet(isPresented:)`, la feuille pouvait s'ouvrir avec une liste encore vide).
    @State private var review: CaptureBatch?
    @State private var message: String? = nil
    /// Page retenue pour ce magasin, rouverte directement (bandeau « Reprise… · Accueil du site »).
    @State private var resumed: StoreSitePage?
    /// Page affichée : retenue pour le magasin quelques instants après chaque changement.
    @State private var currentURL: URL?

    struct CaptureBatch: Identifiable {
        let id = UUID()
        let items: [CapturedPrice]
        let site: DriveSite
        let store: Store?
        /// Produits affichés sans prix sur la page.
        var withoutPrice: [String] = []
        /// Page lue (rayon, recherche) : gardée en mémoire pour être relue automatiquement.
        let pageURL: URL?
        let pageTitle: String?
    }

    init(query: String, preferredChain: String? = nil, startURL: URL? = nil, store: Store? = nil,
         customSite: DriveSite? = nil) {
        self.query = query
        self.startURL = startURL
        self.store = store
        self.customSite = customSite
        let preferred = DriveSite.all.first { site in
            guard let preferredChain else { return false }
            return preferredChain.hasPrefix(site.chainPrefix)
        }
        let initialSite = customSite ?? preferred ?? DriveSite.all[1]
        _site = State(initialValue: initialSite)
        // La mémoire du site de ce magasin (Leclerc Blagnac et Leclerc Saint-Orens ont chacun la leur) ;
        // sans magasin, celle du dernier drive utilisé sur ce site.
        let owner = store ?? AppModel.shared.lastSitePage(siteID: initialSite.id)?.store
        dataOwner = owner
        _session = StateObject(wrappedValue: CaptureSession(siteStore: owner))
    }

    private var sites: [DriveSite] {
        (customSite.map { [$0] } ?? []) + DriveSite.all
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                siteBar
                hint
                WebView(webView: session.webView)
                    .overlay(alignment: .bottom) {
                        if session.running {
                            progressCard
                        } else if let message {
                            troubleCard(message)
                        }
                    }
                    .animation(.snappy, value: session.running)
                    .animation(.snappy, value: message)
            }
            .background(Look.ground)
            .navigationTitle(site.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") {
                        session.stop()
                        dismiss()
                    }
                }
                // Le titre est un menu : changer d'enseigne d'un geste, même celles hors de la barre.
                ToolbarItem(placement: .principal) {
                    Menu {
                        ForEach(sites) { item in
                            Button {
                                site = item
                            } label: {
                                if item == site {
                                    Label(item.name, systemImage: "checkmark")
                                } else {
                                    Text(item.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(site.name).font(.headline).lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .foregroundStyle(Color.primary)
                    }
                    .accessibilityIdentifier("sitePicker")
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Page précédente", systemImage: "chevron.backward") { session.webView.goBack() }
                    Button("Page suivante", systemImage: "chevron.forward") { session.webView.goForward() }
                    Button("Recharger", systemImage: "arrow.clockwise") { session.webView.reload() }
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    // Sans icône : avec les deux, la barre ne montrerait qu'elle.
                    Button("Lire les prix", action: capture)
                        .fontWeight(.semibold)
                        .buttonStyle(.glassProminent)
                        .tint(Color.brandFill)
                        .disabled(session.running)
                        .accessibilityIdentifier("capturePrices")
                }
            }
            .sheet(item: $review) { batch in
                CaptureReviewView(items: batch.items, site: batch.site, preferredStore: batch.store,
                                  withoutPrice: batch.withoutPrice,
                                  pageURL: batch.pageURL, pageTitle: batch.pageTitle) {
                    dismiss()
                }
            }
            .task {
                guard !didLoad else { return }
                didLoad = true
                // Mémoire du site de ce magasin prête (cookies repris de l'ancienne mémoire commune si vide).
                await SiteData.prepare(dataOwner)
                if let startURL {
                    session.webView.load(URLRequest(url: startURL))
                } else {
                    load()
                }
            }
            .onChange(of: site) { _, _ in load() }
            .onReceive(session.webView.publisher(for: \.url)) { url in currentURL = url }
            .task(id: currentURL) {
                // Une fois la page chargée (titre compris), elle est retenue pour le magasin.
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { rememberCurrentPage() }
            }
        }
    }

    /// Magasin auquel rattacher ce site : celui d'où l'on vient, sinon celui du dernier drive utilisé sur ce site ;
    /// seulement un magasin de cette enseigne (on a pu changer d'enseigne dans la barre).
    private var siteStore: Store? {
        // La page dit elle-même son drive (Leclerc : « magasin-123121 ») : son magasin d'abord.
        if let url = session.webView.url, let owner = model.store(forDriveOf: url, siteID: site.id) {
            return owner
        }
        return [store, dataOwner, model.lastSitePage(siteID: site.id)?.store]
            .compactMap { $0 }
            .first { site.matches($0) || site.id == "magasin-" + $0.id }
    }

    private func rememberCurrentPage() {
        guard let url = session.webView.url, let target = siteStore else { return }
        model.rememberSitePage(store: target, site: site, url: url, title: session.webView.title)
    }

    /// Page où reprendre : celle retenue pour ce magasin sur ce site ; sans magasin, la dernière vue sur ce site.
    /// Pas quand on cherche un produit précis sur un site qui a une recherche.
    private func resumePage(for site: DriveSite) -> StoreSitePage? {
        let searching = !query.trimmed.isEmpty && site.searchTemplate.contains("{q}")
        guard !searching else { return nil }
        if let store { return model.sitePage(for: store, siteID: site.id) }
        return model.lastSitePage(siteID: site.id)
    }

    /// « Accueil du site » : repartir de l'accueil (ou des rayons) plutôt que de la page retenue.
    private func loadSiteHome() {
        resumed = nil
        message = nil
        guard let url = site.startURL else { return }
        session.webView.load(URLRequest(url: url))
    }

    /// Sous les enseignes : la page reprise, ou ce qu'il faut faire d'abord sur ce site.
    @ViewBuilder
    private var hint: some View {
        if let resumed {
            // Le site rouvert là où l'on était pour ce magasin (son drive, son rayon).
            HStack(spacing: 8) {
                InlineLabel("\(resumed.store.name) · \(resumed.displayTitle)", systemImage: "clock")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("Accueil du site") { loadSiteHome() }
                    .fontWeight(.medium)
                    .accessibilityIdentifier("siteHome")
            }
            .font(.footnote)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        } else if site.choosesStore {
            // Drives (Leclerc, Carrefour, Auchan, Intermarché, U…) : pas de prix tant qu'aucun magasin n'est choisi.
            InlineLabel("Choisissez d'abord votre magasin sur le site.", systemImage: "storefront")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    /// Pendant la lecture : nombre de produits déjà lus, et « Arrêter » pour vérifier ce qui est lu.
    private var progressCard: some View {
        HStack(spacing: 12) {
            Spinner()
            VStack(alignment: .leading, spacing: 2) {
                Text("Lecture des prix…")
                    .font(.headline)
                Text(session.count == 1 ? "1 produit lu" : "\(session.count) produits lus")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 8)
            Button("Arrêter") { session.stop() }
                .buttonStyle(.glass)
                .accessibilityIdentifier("stopCapture")
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: Look.corner))
        .padding(12)
    }

    /// Rien de lisible sur la page : quoi faire.
    private func troubleCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            TroubleLabel(text: text)
            Spacer(minLength: 0)
            CrossButton(title: "Fermer ce message") { message = nil }
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: Look.corner))
        .padding(12)
    }

    private var siteBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(sites) { item in
                        Chip(title: item.name, selected: item == site) { site = item }
                            .id(item.id)
                            .accessibilityIdentifier("site-\(item.id)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            // L'enseigne choisie reste visible (Aldi est en bout de barre).
            .onAppear { proxy.scrollTo(site.id, anchor: .center) }
            .onChange(of: site) { _, new in
                withAnimation { proxy.scrollTo(new.id, anchor: .center) }
            }
        }
    }

    /// Recherche du produit sur le site choisi (ou ses rayons / son accueil si rien n'est cherché).
    private func load() {
        message = nil
        if let page = resumePage(for: site), let url = URL(string: page.url) {
            resumed = page
            session.webView.load(URLRequest(url: url))
            return
        }
        resumed = nil
        let url = query.trimmed.isEmpty ? site.startURL : site.url(for: query)
        guard let url else { return }
        session.webView.load(URLRequest(url: url))
    }

    /// Lit tous les produits : défile, « Voir plus », pages suivantes ; « Arrêter » rend ce qui est déjà lu.
    private func capture() {
        message = nil
        session.start(script: DriveCaptureParser.fullScript) { json in
            let found = DriveCaptureParser.parse(json)
            let withoutPrice = session.withoutPrice
            let page = Log.describe(session.webView.url)
            if found.count <= 2 {
                // Presque rien de lu : la structure de la page, pour comprendre (à partager depuis le journal).
                session.describePage { structure in
                    let summary = found.isEmpty ? "aucun prix lisible sur la page" : "seulement \(found.count) prix lus"
                    Log.warning(.sites, "Site \(site.name) : \(summary)",
                                details: [Fmt.join(session.webView.title, page),
                                          found.isEmpty ? "Réponse du script : \(String(json.prefix(200)))"
                                                        : "Lu : " + found.map { "\($0.name) \(Fmt.price($0.price, model.settings.currency))" }.joined(separator: " ; "),
                                          structure].compactMap { $0 }.joined(separator: "\n"))
                }
            } else {
                Log.info(.sites, "Site \(site.name) : \(found.count) prix lus"
                            + (withoutPrice.isEmpty ? "" : " · \(withoutPrice.count) sans prix"),
                         details: withoutPrice.isEmpty ? page : page + "\nSans prix : " + withoutPrice.joined(separator: ", "))
            }
            if found.isEmpty {
                message = site.choosesStore
                    ? "Aucun prix sur cette page. Choisissez votre magasin sur le site, ouvrez un rayon, puis réessayez."
                    : "Aucun prix sur cette page. Ouvrez un rayon ou une recherche, puis réessayez."
            } else {
                review = CaptureBatch(items: found, site: site, store: siteStore, withoutPrice: withoutPrice,
                                      pageURL: session.webView.url, pageTitle: session.webView.title)
            }
        }
    }
}

/// Vérification des prix lus avant de les ajouter à « Mes prix ».
struct CaptureReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State var items: [CapturedPrice]
    let site: DriveSite
    /// Magasin d'où l'on a ouvert le site (carte, fiche) : choisi d'office.
    let preferredStore: Store?
    /// Produits affichés sans prix sur la page (indisponibles, prix en magasin…).
    let withoutPrice: [String]
    let pageURL: URL?
    let pageTitle: String?
    let onSaved: () -> Void

    @State private var storeID = ""
    /// Filtre de la liste (utile quand des centaines de produits ont été lus).
    @State private var filter = ""
    /// Garder ce rayon en mémoire et le relire automatiquement.
    @State private var track = true

    init(items: [CapturedPrice], site: DriveSite, preferredStore: Store? = nil, withoutPrice: [String] = [],
         pageURL: URL? = nil, pageTitle: String? = nil, onSaved: @escaping () -> Void) {
        _items = State(initialValue: items)
        self.site = site
        self.preferredStore = preferredStore
        self.withoutPrice = withoutPrice
        self.pageURL = pageURL
        self.pageTitle = pageTitle
        self.onSaved = onSaved
    }

    private var storeChoices: [Store] { model.storesByDistance(including: preferredStore) }
    private var selectedStore: Store? { storeChoices.first { $0.id == storeID } }
    private var includedCount: Int { items.filter(\.include).count }

    private func matchesFilter(_ item: CapturedPrice) -> Bool {
        let text = filter.trimmed
        return text.isEmpty || item.name.localizedCaseInsensitiveContains(text)
            || (item.brand ?? "").localizedCaseInsensitiveContains(text)
    }

    var body: some View {
        let shown = $items.filter { matchesFilter($0.wrappedValue) }
        let allIncluded = shown.allSatisfy(\.wrappedValue.include)

        NavigationStack {
            Form {
                Section {
                    Picker("Magasin", selection: $storeID) {
                        Text("Choisir…").tag("")
                        ForEach(storeChoices) { store in
                            Text(store.name).tag(store.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                } footer: {
                    Text(site.choosesStore ? "Le magasin choisi sur le site. En rayon, les prix peuvent être un peu différents."
                                           : "Celui où vous faites vos courses. En rayon, les prix peuvent être un peu différents.")
                }

                if pageURL != nil {
                    Section {
                        Toggle("Garder ce rayon à jour", isOn: $track)
                            .tint(Color.brandFill)
                            .accessibilityIdentifier("trackPage")
                    } footer: {
                        Text("Ses prix sont relus quand vous ouvrez l'app, et si possible quand elle est fermée. Une notification vous prévient des baisses.")
                    }
                }

                Section {
                    ForEach(shown) { item in
                        CapturedPriceRow(item: item, currency: model.settings.currency)
                    }
                } header: {
                    HStack {
                        Text("\(includedCount) prix sur \(items.count)")
                        Spacer()
                        Button(allIncluded ? "Tout décocher" : "Tout cocher") {
                            for item in shown { item.wrappedValue.include = !allIncluded }
                        }
                        .font(.subheadline)
                        .textCase(nil)
                    }
                } footer: {
                    Text("Ces prix restent dans l'app : ils ne sont pas partagés.")
                }

                if !withoutPrice.isEmpty {
                    Section("Sans prix sur le site") {
                        Text(withoutPrice.map(DriveCaptureParser.sentenceCase).joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Prix lus")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .automatic),
                        prompt: "Filtrer les produits lus")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") { save() }
                        .disabled(selectedStore == nil || includedCount == 0)
                }
            }
            .onAppear {
                guard storeID.isEmpty else { return }
                if let preferredStore {
                    storeID = preferredStore.id
                } else if let store = storeChoices.first(where: { site.matches($0) }) {
                    storeID = store.id
                }
            }
        }
    }

    /// Prix dans « Mes prix » (sans doublon : un prix inchangé est daté du jour) et, si demandé, rayon suivi.
    private func save() {
        guard let store = selectedStore else { return }
        model.recordCapture(items, site: site, store: store, pageURL: pageURL, pageTitle: pageTitle, track: track)
        dismiss()
        onSaved()
    }
}

/// Un prix lu sur le site : toucher la ligne le garde ou l'écarte.
private struct CapturedPriceRow: View {
    @Binding var item: CapturedPrice
    let currency: String

    var body: some View {
        Button {
            item.include.toggle()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.include ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.include ? Color.brand : Color.secondary)
                ProductThumb(url: item.image, size: 44, name: item.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.subheadline)
                        .lineLimit(2)
                    let details = Fmt.join(item.brand, item.quantity)
                    if !details.isEmpty {
                        Text(details)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if item.promo { PromoBadge() }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.price(item.price, currency))
                        .font(.headline.monospacedDigit())
                    if let old = item.oldPrice {
                        Text(Fmt.price(old, currency))
                            .font(.footnote.monospacedDigit())
                            .strikethrough()
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item.include ? .isSelected : [])
    }
}

/// WKWebView dans SwiftUI.
struct WebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
