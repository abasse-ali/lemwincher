import SwiftUI
import MapKit

/// Fiche d'un magasin : où il est, son site, ses horaires et les prix connus.
struct StoreDetailView: View {
    @Environment(AppModel.self) private var model
    let store: Store

    @State private var community: [PriceObservation] = []
    @State private var loading = false
    @State private var trouble: String? = nil
    @State private var showAddPrice = false
    @State private var filter = ""
    /// Site de l'enseigne ou du magasin ouvert dans le navigateur de l'app.
    @State private var browser: StoreBrowserRequest?

    private var observations: [PriceObservation] {
        let all = PriceEngine.latestPerProduct(community + model.myObservations(storeID: store.id))
            .sorted { $0.productName.localizedCaseInsensitiveCompare($1.productName) == .orderedAscending }
        let text = filter.trimmed
        return text.isEmpty ? all : all.filter { $0.productName.localizedStandardContains(text) }
    }

    var body: some View {
        let observations = self.observations
        List {
            if filter.trimmed.isEmpty {
                header
                siteSection
                infoSection
            }
            pricesSection(observations)
        }
        .startsAtTop()
        .searchable(text: $filter, prompt: "Chercher un produit")
        .navigationTitle(store.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAddPrice) {
            AddPriceView(store: store)
        }
        .storeBrowser($browser, store: store)
        .loads(for: store.id) {
            await load()
            return trouble == nil
        }
        .refreshable { await Task { await load() }.value }
    }

    private var header: some View {
        let favorite = model.isFavorite(store)
        return Section {
            VStack(alignment: .leading, spacing: 16) {
                MapCard(region: MapPins.region(around: store.coordinate, covering: [], size: MapPins.cardSize), expands: false) {
                    UserAnnotation()
                    Annotation(store.name, coordinate: store.coordinate) { StorePin(store: store) }
                        .annotationTitles(.hidden)
                }
                HStack(spacing: 12) {
                    StoreLogo(url: store.displayLogoURL, size: 52, chainKey: store.chainKey)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.name)
                            .font(.title2.bold())
                            .lineLimit(2)
                        let place = Fmt.join(store.distance(from: model.referenceLocation).map { Fmt.distance($0) }, store.address)
                        if !place.isEmpty {
                            Text(place)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
                HStack(spacing: 10) {
                    if let url = store.directionsURL {
                        Link(destination: url) {
                            ActionTileLabel(title: "Itinéraire", systemImage: "arrow.triangle.turn.up.right.diamond")
                        }
                    }
                    if let phone = store.phoneURL {
                        Link(destination: phone) {
                            ActionTileLabel(title: "Appeler", systemImage: "phone")
                        }
                    }
                    Button {
                        model.toggleFavorite(store)
                    } label: {
                        ActionTileLabel(title: "Favori", systemImage: favorite ? "star.fill" : "star")
                    }
                    .accessibilityLabel(favorite ? "Retirer de mes magasins" : "Ajouter à mes magasins")
                    Button {
                        showAddPrice = true
                    } label: {
                        ActionTileLabel(title: "Noter un prix", systemImage: "tag")
                    }
                }
                .buttonStyle(PressStyle())
            }
            .clearListRow(top: 0, bottom: 0)
        }
    }

    /// Le site de l'enseigne, mes rayons suivis dans ce magasin, et le site propre du magasin.
    @ViewBuilder
    private var siteSection: some View {
        let pages = model.state.trackedPages.filter { $0.store.id == store.id }
        let chainSite = DriveSite.forStore(store)
        if chainSite != nil || store.websiteURL != nil {
            Section {
                StoreSiteButton(store: store, request: $browser)
                    .clearListRow(top: 0, bottom: 0)
            }
            let known = model.state.sitePages.contains { $0.store.id == store.id }
            if !pages.isEmpty || known || (chainSite != nil && store.websiteURL != nil) {
                Section {
                    ForEach(pages) { page in
                        Button {
                            if let url = URL(string: page.url) { browser = .page(url) }
                        } label: {
                            LabeledContent(page.shortTitle, value: "Rayon suivi")
                                .lineLimit(1)
                        }
                        .accessibilityIdentifier("storeTrackedPage")
                    }
                    if let website = store.websiteURL, chainSite != nil {
                        Button("Site propre à ce magasin") { browser = .website(website) }
                    }
                    if known {
                        // Mauvais drive choisi sur le site : on repart de zéro pour ce magasin (les autres ne bougent pas).
                        Button("Oublier le drive choisi", role: .destructive) { model.forgetSites(of: store) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var infoSection: some View {
        let entry = model.chainIndex?.entry(for: store.chainKey)
        if store.hours != nil || store.openingHours != nil || entry != nil {
            Section {
                if let hours = store.hours {
                    let today = OpeningHours.weekdayIndex(of: Date(), calendar: .current)
                    DisclosureGroup {
                        ForEach(0..<7, id: \.self) { day in
                            LabeledContent(OpeningHours.dayLabels[day]) {
                                Text(hours.description(forDay: day))
                                    .monospacedDigit()
                                    .foregroundStyle(day == today ? Color.primary : Color.secondary)
                            }
                            .fontWeight(day == today ? .semibold : .regular)
                        }
                    } label: {
                        Text(hours.statusText(at: Date()))
                            .foregroundStyle(hours.status(at: Date()).isOpen ? Color.brand : Color.primary)
                    }
                } else if let raw = store.openingHours {
                    LabeledContent("Horaires", value: raw)
                }
                if let entry {
                    LabeledContent("Prix chez \(entry.name)") {
                        ChainIndexBadge(entry: entry)
                    }
                }
            }
        }
    }

    private func pricesSection(_ observations: [PriceObservation]) -> some View {
        Section {
            if observations.isEmpty {
                if loading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Chargement des prix…").foregroundStyle(.secondary)
                    }
                } else if let trouble {
                    TroubleLabel(text: trouble)
                } else {
                    Text(filter.trimmed.isEmpty ? "Aucun prix connu dans ce magasin pour l'instant." : "Aucun produit de ce nom.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(observations) { obs in
                NavigationLink(value: obs.product) {
                    ObservationRow(obs: obs, showStore: false)
                }
            }
        } header: {
            Text("Prix connus")
        } footer: {
            if !observations.isEmpty {
                Text("Dernier prix de chaque produit, d'après Open Prices et vos relevés.")
            }
        }
    }

    private func load() async {
        loading = true
        trouble = nil
        do {
            community = PriceEngine.observations(from: try await OpenPricesAPI.pricesAt(store: store))
        } catch {
            if !error.isCancellation { trouble = "Prix de la communauté indisponibles. \(error.localizedDescription)" }
        }
        loading = false
    }
}
