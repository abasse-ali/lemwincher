import SwiftUI

/// Ouvre la fiche d'un rayon suivi (par son identifiant : la fiche suit les mises à jour).
struct TrackedPageRoute: Hashable {
    let id: UUID
}

/// Onglet Produits : les rayons des sites d'enseignes gardés en mémoire.
struct TrackedPagesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let pages = model.state.trackedPages
        if !pages.isEmpty {
            Section {
                ForEach(pages) { page in
                    NavigationLink(value: TrackedPageRoute(id: page.id)) {
                        TrackedPageRow(page: page)
                    }
                    .accessibilityIdentifier("trackedPageRow")
                }
                .onDelete { offsets in
                    model.state.trackedPages.remove(atOffsets: offsets)
                }
            } header: {
                HStack {
                    Text("Mes rayons en ligne")
                    Spacer()
                    if model.trackedRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Mettre à jour") {
                            Task { await model.refreshTrackedPages(force: true) }
                        }
                        .font(.subheadline)
                        .textCase(nil)
                    }
                }
            }
        }
    }
}

struct TrackedPageRow: View {
    let page: TrackedPage

    /// « Mis à jour il y a 2 h · 3 changements », « En pause ».
    private var state: String {
        guard page.autoUpdate else { return "En pause" }
        let changes = page.lastChanges == 0 ? nil
            : page.lastChanges == 1 ? "1 changement" : "\(page.lastChanges) changements"
        return Fmt.join("Mis à jour \(Fmt.ago(page.lastChecked))", changes)
    }

    var body: some View {
        HStack(spacing: 12) {
            StoreLogo(url: page.store.displayLogoURL, size: 44, chainKey: page.store.chainKey)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.shortTitle)
                    .lineLimit(2)
                Text(Fmt.join(page.store.name,
                              page.productCodes.count == 1 ? "1 produit" : "\(page.productCodes.count) produits"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(page.lastError ?? state)
                    .font(.footnote)
                    .foregroundStyle(page.lastError == nil ? Color.secondary : Color.red)
                    .lineLimit(2)
            }
        }
    }
}

/// Fiche d'un rayon suivi : ses produits avec le dernier prix et sa variation, mise à jour, page.
struct TrackedPageView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let pageID: UUID

    @State private var filter = ""
    @State private var showPage = false

    private var autoUpdate: Binding<Bool> {
        Binding(get: { model.state.trackedPages.first { $0.id == pageID }?.autoUpdate ?? false },
                set: { value in
                    if let index = model.state.trackedPages.firstIndex(where: { $0.id == pageID }) {
                        model.state.trackedPages[index].autoUpdate = value
                    }
                })
    }

    var body: some View {
        if let page = model.state.trackedPages.first(where: { $0.id == pageID }) {
            let currency = model.settings.currency
            let products = model.trackedProducts(page).filter { entry in
                filter.trimmed.isEmpty || entry.latest.product.name.localizedCaseInsensitiveContains(filter.trimmed)
            }
            List {
                Section {
                    LabeledContent("Magasin", value: page.store.name)
                    LabeledContent("Mis à jour", value: Fmt.ago(page.lastChecked))
                    if let error = page.lastError { TroubleLabel(text: error) }
                    Toggle("Mise à jour automatique", isOn: autoUpdate)
                        .tint(Color.brandFill)
                    Button {
                        Task { await model.refreshTrackedPages(only: page.id) }
                    } label: {
                        HStack {
                            Label("Mettre à jour maintenant", systemImage: "arrow.clockwise")
                            if model.trackedRefreshing {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(model.trackedRefreshing)
                    .accessibilityIdentifier("refreshTrackedPage")
                    Button("Ouvrir la page", systemImage: "safari") { showPage = true }
                }

                Section {
                    ForEach(products) { entry in
                        NavigationLink(value: entry.latest.product) {
                            TrackedProductRow(latest: entry.latest, previous: entry.previous, currency: currency)
                        }
                    }
                } header: {
                    Text(products.count == 1 ? "1 produit" : "\(products.count) produits")
                }

                Section {
                    Button("Ne plus suivre ce rayon", role: .destructive) {
                        model.state.trackedPages.removeAll { $0.id == pageID }
                        dismiss()
                    }
                } footer: {
                    Text("Les prix déjà relevés restent dans « Mes prix ».")
                }
            }
            .startsAtTop()
            .navigationTitle(page.shortTitle)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $filter, prompt: "Filtrer les produits")
            .refreshable { await model.refreshTrackedPages(only: page.id) }
            .fullScreenCover(isPresented: $showPage) {
                let site = DriveSite.all.first { $0.name == page.siteName }
                let url = URL(string: page.url)
                DriveCaptureView(query: "", preferredChain: site?.chainPrefix, startURL: url, store: page.store,
                                 customSite: site == nil ? url.map { DriveSite.custom(for: page.store, url: $0) } : nil)
            }
        } else {
            ContentUnavailableView("Ce rayon n'est plus suivi", systemImage: "tray")
        }
    }
}

/// Un produit d'un rayon suivi : photo, nom, dernier prix, variation.
struct TrackedProductRow: View {
    let latest: MyPrice
    let previous: MyPrice?
    let currency: String

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: latest.product.imageURL, size: 48, name: latest.product.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(latest.product.name)
                    .lineLimit(2)
                let details = Fmt.join(latest.product.brand, latest.product.quantity)
                if !details.isEmpty {
                    Text(details)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if latest.isDiscounted { PromoBadge() }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.price(latest.price, currency))
                    .font(.headline.monospacedDigit())
                if let previous, abs(previous.price - latest.price) >= 0.005 {
                    // Depuis la lecture précédente : une baisse en vert, une hausse en gris.
                    let drop = latest.price < previous.price
                    InlineLabel(Fmt.price(abs(latest.price - previous.price), currency),
                                systemImage: drop ? "arrow.down" : "arrow.up", spacing: 3)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(drop ? Color.brand : Color.secondary)
                        .accessibilityLabel((drop ? "En baisse de " : "En hausse de ")
                                            + Fmt.price(abs(latest.price - previous.price), currency))
                }
            }
            .fixedSize()
        }
    }
}
