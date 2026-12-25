import SwiftUI
import MapKit
import UniformTypeIdentifiers

/// Réglages (⚙︎) : une page courte, le détail dans des sous-pages.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        @Bindable var bindable = model
        let settings = model.settings
        let problems = AppLog.shared.recentProblems()
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        AreaPage()
                    } label: {
                        row("Zone", "location", settings.useHome && settings.home != nil
                            ? "Domicile, \(Int(settings.radiusKm)) km" : "\(Int(settings.radiusKm)) km autour de moi")
                    }
                    NavigationLink {
                        FavoriteStoresPage()
                    } label: {
                        row("Magasins favoris", "star", settings.favoriteStores.isEmpty ? "Aucun" : "\(settings.favoriteStores.count)")
                    }
                    NavigationLink {
                        KitchenPage()
                    } label: {
                        row("Alimentation et cuisine", "fork.knife",
                            settings.vegetarian ? "Végétarien" : settings.noPork ? "Sans porc" : "")
                    }
                }

                Section {
                    Picker(selection: $bindable.state.settings.appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.label).tag($0) }
                    } label: {
                        Label("Apparence", systemImage: "circle.lefthalf.filled")
                    }
                    Picker(selection: $bindable.state.settings.fuelType) {
                        ForEach(FuelType.allCases) { Text($0.label).tag($0) }
                    } label: {
                        Label("Carburant", systemImage: "fuelpump")
                    }
                    Picker(selection: $bindable.state.settings.currency) {
                        ForEach(AppSettings.currencies, id: \.self) { code in
                            Text(Fmt.currencyName(code)).tag(code)
                        }
                    } label: {
                        Label("Devise", systemImage: "eurosign.circle")
                    }
                }

                Section {
                    NavigationLink {
                        NotificationsPage()
                    } label: {
                        row("Notifications", "bell")
                    }
                    NavigationLink {
                        InstallationPage()
                    } label: {
                        row("Installation", "arrow.down.app", UpdateWatch.shared.available != nil ? "Nouvelle version"
                            : Renewal.current?.end.map { Signature.left($0) } ?? "")
                    }
                    .accessibilityIdentifier("installationLink")
                    NavigationLink {
                        BackupPage()
                    } label: {
                        row("Sauvegarde", "externaldrive")
                    }
                    NavigationLink {
                        SharingPage()
                    } label: {
                        row("Partager mes prix", "person.2", model.account.isLoggedIn ? "Connecté" : "")
                    }
                    NavigationLink {
                        LogView()
                    } label: {
                        row("Journal de l'app", "list.bullet.rectangle",
                            problems > 0 ? "\(problems) problème\(problems > 1 ? "s" : "")" : "")
                    }
                    .accessibilityIdentifier("logLink")
                    NavigationLink {
                        SourcesPage()
                    } label: {
                        row("D'où viennent les données", "info.circle")
                    }
                }

                Section {
                    Button("Effacer toutes mes données", role: .destructive) {
                        confirmReset = true
                    }
                } footer: {
                    Text("Vos données restent sur cet iPhone. Avec Siri : « Ajoute à ma liste Lemwincher ».")
                }

                Section {
                    VStack(spacing: 8) {
                        BrandLogo(size: 60)
                        Text("Lemwincher").font(.headline)
                        Text("Version \(InstallationPage.version)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .accessibilityElement(children: .combine)
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                        .accessibilityIdentifier("closeSettings")
                }
            }
            .confirmationDialog("Effacer vos relevés de prix, votre liste, vos dépenses, vos recettes et vos réglages ?",
                                isPresented: $confirmReset,
                                titleVisibility: .visible) {
                Button("Tout effacer", role: .destructive) {
                    model.resetAll()
                }
            }
        }
    }

    private func row(_ title: String, _ symbol: String, _ value: String = "") -> some View {
        LabeledContent {
            Text(value)
        } label: {
            Label(title, systemImage: symbol)
        }
    }
}

// MARK: - Zone

/// Rayon de recherche, autour de ma position ou de mon domicile.
private struct AreaPage: View {
    @Environment(AppModel.self) private var model
    /// Rayon pendant que le doigt le règle : appliqué une fois levé, car chaque changement relance les recherches.
    @State private var radius: Double? = nil
    @State private var address = ""
    @State private var searching = false
    @State private var trouble: String? = nil

    var body: some View {
        @Bindable var bindable = model
        Form {
            Section {
                LabeledContent("Rayon de recherche") {
                    Text("\(Int(radius ?? model.settings.radiusKm)) km").monospacedDigit()
                }
                Slider(value: Binding { radius ?? model.settings.radiusKm } set: { radius = $0 }, in: 1...20, step: 1) {
                    Text("Rayon de recherche")
                } onEditingChanged: { editing in
                    if !editing { applyRadius() }
                }
            } footer: {
                Text("En ville, 8 km comprennent les hypermarchés de périphérie.")
            }

            Section {
                Picker("Comparer autour de", selection: $bindable.state.settings.useHome) {
                    Text("Ma position").tag(false)
                    Text("Mon domicile").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)

                if let home = model.settings.homeLabel, model.settings.home != nil {
                    LabeledContent("Domicile", value: home)
                }
                HStack {
                    TextField("Adresse du domicile", text: $address)
                        .textContentType(.fullStreetAddress)
                        .submitLabel(.search)
                        .onSubmit { Task { await searchAddress() } }
                    if searching {
                        Spinner()
                    } else if !address.trimmed.isEmpty {
                        Button("Chercher") { Task { await searchAddress() } }
                            .buttonStyle(.borderless)
                    }
                }
                if model.locationManager.location != nil {
                    Button("Je suis chez moi en ce moment") { useCurrentPosition() }
                }
                if let trouble { TroubleLabel(text: trouble) }
            } footer: {
                Text("Avec « Mon domicile », les magasins comparés restent ceux de votre quartier, où que vous soyez.")
            }
        }
        .navigationTitle("Zone")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear(perform: applyRadius)
    }

    private func applyRadius() {
        guard let radius else { return }
        model.settings.radiusKm = radius
        self.radius = nil
    }

    private func useCurrentPosition() {
        guard let location = model.locationManager.location else { return }
        setHome(location.coordinate, label: "Position du \(Signature.date(Date()))")
    }

    private func setHome(_ coordinate: CLLocationCoordinate2D, label: String) {
        model.state.settings.home = GeoPoint(lat: coordinate.latitude, lon: coordinate.longitude)
        model.state.settings.homeLabel = label
        model.state.settings.useHome = true
        trouble = nil
    }

    @MainActor
    private func searchAddress() async {
        let query = address.trimmed
        guard !query.isEmpty else { return }
        searching = true
        defer { searching = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let location = model.locationManager.location {
            request.region = MKCoordinateRegion(center: location.coordinate,
                                                latitudinalMeters: 100_000, longitudinalMeters: 100_000)
        }
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else {
            trouble = "Adresse introuvable."
            return
        }
        setHome(item.placemark.coordinate, label: item.placemark.title ?? query)
        address = ""
    }
}

// MARK: - Magasins favoris

private struct FavoriteStoresPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(model.settings.favoriteStores) { store in
                HStack(spacing: 12) {
                    StoreLogo(url: store.displayLogoURL, chainKey: store.chainKey)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.name)
                        if let address = store.address {
                            Text(address).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete { offsets in
                model.state.settings.favoriteStores.remove(atOffsets: offsets)
            }
        }
        .overlay {
            if model.settings.favoriteStores.isEmpty {
                ContentUnavailableView("Aucun magasin favori", systemImage: "star",
                                       description: Text("Touchez l'étoile dans la fiche d'un magasin."))
            }
        }
        .navigationTitle("Magasins favoris")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.settings.favoriteStores.isEmpty { EditButton() }
        }
    }
}

// MARK: - Alimentation et cuisine

private struct KitchenPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var bindable = model
        Form {
            Section {
                Toggle("Sans porc", isOn: $bindable.state.settings.noPork)
            } footer: {
                Text("Recettes et produits proposés sans porc. La fiche d'un produit signale le porc et la gélatine.")
            }
            Section {
                Toggle("Recettes végétariennes", isOn: $bindable.state.settings.vegetarian)
                Picker("Je cuisine pour", selection: $bindable.state.settings.defaultServings) {
                    ForEach([1, 2, 4, 6], id: \.self) { count in
                        Text(count == 1 ? "1 personne" : "\(count) personnes").tag(count)
                    }
                }
                Toggle("Lire les étapes à voix haute", isOn: $bindable.state.settings.readStepsAloud)
            }
        }
        .navigationTitle("Alimentation et cuisine")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Sauvegarde

private struct BackupPage: View {
    @Environment(AppModel.self) private var model
    @State private var showImporter = false
    @State private var message: String? = nil

    var body: some View {
        Form {
            Section {
                ShareLink(item: BackupExport(state: model.state), preview: SharePreview("Sauvegarde Lemwincher")) {
                    Label("Exporter une sauvegarde", systemImage: "square.and.arrow.up")
                }
                Button {
                    showImporter = true
                } label: {
                    Label("Restaurer une sauvegarde", systemImage: "square.and.arrow.down")
                }
            } footer: {
                Text("Tout ce que contient l'app, dans un fichier à garder où vous voulez. Restaurer ajoute sans rien effacer.")
            }
        }
        .navigationTitle("Sauvegarde")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], onCompletion: restore)
        .alert("Restauration", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: {
            Text(message ?? "")
        }
    }

    private func restore(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let summary = try model.importBackup(try Data(contentsOf: url))
            message = summary.text
            Log.success(.backup, "Sauvegarde restaurée", details: summary.text)
        } catch {
            message = "Ce fichier n'est pas une sauvegarde de Lemwincher."
            Log.error(.backup, "Restauration impossible", details: error.localizedDescription)
        }
    }
}

/// Fichier de sauvegarde partagé (Fichiers, iCloud Drive, AirDrop, e-mail…), écrit seulement quand on l'envoie.
struct BackupExport: Transferable {
    let state: PersistedState

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try Backup.export($0.state) }
            .suggestedFileName("lemwincher-sauvegarde.json")
    }
}

// MARK: - Compte Open Prices

private struct SharingPage: View {
    @Environment(AppModel.self) private var model
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        let account = model.account
        Form {
            if account.isLoggedIn {
                let shared = model.state.myPrices.filter { $0.sharedPriceID != nil }.count
                Section {
                    LabeledContent("Compte", value: account.username ?? "Open Food Facts")
                    LabeledContent("Prix partagés", value: Fmt.count(shared))
                    Button("Se déconnecter", role: .destructive) { account.logout() }
                }
            } else {
                Section {
                    TextField("Identifiant Open Food Facts", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Mot de passe", text: $password)
                        .textContentType(.password)
                    Button {
                        Task {
                            if await account.login(username: username, password: password) { password = "" }
                        }
                    } label: {
                        if account.isWorking { Spinner() } else { Text("Se connecter") }
                    }
                    .disabled(account.isWorking || username.trimmed.isEmpty || password.isEmpty)
                    if let error = account.lastError { TroubleLabel(text: error) }
                } footer: {
                    Text("Facultatif. Vos prix, avec la photo de l'étiquette, rejoignent la base commune Open Prices et rendent les comparaisons plus justes. Le mot de passe n'est pas gardé.")
                }
                Section {
                    Link("Créer un compte gratuit", destination: URL(string: "https://prices.openfoodfacts.org")!)
                }
            }
        }
        .navigationTitle("Partager mes prix")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Sources

private struct SourcesPage: View {
    private let sources: [(title: String, detail: String, url: String)] = [
        ("Open Prices", "Prix relevés par la communauté (licence ODbL)", "https://prices.openfoodfacts.org"),
        ("Open Food Facts", "Produits, ingrédients, Nutri-Score", "https://world.openfoodfacts.org"),
        ("OpenStreetMap", "Magasins et horaires (© contributeurs)", "https://www.openstreetmap.org/copyright"),
        ("Prix des carburants", "Ministère de l'Économie", "https://www.prix-carburants.gouv.fr"),
        ("RappelConso", "Rappels officiels de produits", "https://rappel.conso.gouv.fr"),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(sources, id: \.title) { source in
                    Link(destination: URL(string: source.url)!) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.title)
                            // Gris, pas un vert délavé : dans un lien, « secondary » reprend sa couleur.
                            Text(source.detail)
                                .font(.footnote)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            } footer: {
                Text("Lemwincher n'est liée à aucune enseigne.")
            }
        }
        .navigationTitle("D'où viennent les données")
        .navigationBarTitleDisplayMode(.inline)
    }
}
