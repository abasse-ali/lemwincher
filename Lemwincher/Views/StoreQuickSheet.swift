import SwiftUI

/// Site à ouvrir dans le navigateur de l'app depuis un magasin.
enum StoreBrowserRequest: Identifiable {
    /// Site de l'enseigne (Aldi, Leclerc Drive…), rouvert sur la page retenue pour ce magasin, sinon ses rayons.
    case chain(DriveSite)
    /// Site propre du magasin (adresse connue d'OpenStreetMap).
    case website(URL)
    /// Une page précise du site (rayon suivi).
    case page(URL)

    var id: String {
        switch self {
        case .chain(let site): return "chain:" + site.id
        case .website(let url): return "web:" + url.absoluteString
        case .page(let url): return "page:" + url.absoluteString
        }
    }
}

/// Ouvre le site d'un magasin dans l'app, pour voir ses rayons et en lire les prix.
struct StoreSiteButton: View {
    @Environment(AppModel.self) private var model
    let store: Store
    @Binding var request: StoreBrowserRequest?

    var body: some View {
        if let site = DriveSite.forStore(store) {
            button("Prix sur le site \(site.name)", siteID: site.id, opens: .chain(site))
        } else if let website = store.websiteURL {
            button("Prix sur le site du magasin", siteID: DriveSite.custom(for: store, url: website).id, opens: .website(website))
        }
    }

    /// Le bouton, et la page où il reprend pour ce magasin (son drive, son dernier rayon).
    private func button(_ title: String, siteID: String, opens: StoreBrowserRequest) -> some View {
        VStack(spacing: 8) {
            Button {
                request = opens
            } label: {
                WideLabel(title: title, systemImage: "safari")
            }
            .primaryButton()
            .accessibilityIdentifier("storeSiteButton")
            if let page = model.sitePage(for: store, siteID: siteID) {
                Text("Reprend à « \(page.displayTitle) »")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

extension View {
    /// Ouvre le navigateur de l'app sur le site demandé, avec le magasin choisi d'office pour les prix.
    func storeBrowser(_ request: Binding<StoreBrowserRequest?>, store: Store) -> some View {
        fullScreenCover(item: request) { request in
            switch request {
            case .chain(let site):
                // Sans adresse de départ : la page retenue pour ce magasin, sinon les rayons du site.
                DriveCaptureView(query: "", preferredChain: site.chainPrefix, store: store)
            case .website(let url):
                DriveCaptureView(query: "", store: store, customSite: DriveSite.custom(for: store, url: url))
            case .page(let url):
                if let site = DriveSite.forStore(store) {
                    DriveCaptureView(query: "", preferredChain: site.chainPrefix, startURL: url, store: store)
                } else {
                    DriveCaptureView(query: "", startURL: url, store: store,
                                     customSite: store.websiteURL.map { DriveSite.custom(for: store, url: $0) })
                }
            }
        }
    }
}

/// Fiche rapide d'un magasin touché sur la carte : son site (rayons et prix), l'itinéraire, la fiche complète.
struct StoreQuickSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let store: Store
    let onOpenDetail: () -> Void

    @State private var browser: StoreBrowserRequest?

    var body: some View {
        let favorite = model.isFavorite(store)
        VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                StoreLogo(url: store.displayLogoURL, size: 52, chainKey: store.chainKey)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.name)
                        .font(.title3.bold())
                        .lineLimit(2)
                    let details = Fmt.join(store.distance(from: model.referenceLocation).map { Fmt.distance($0) }, store.address)
                    if !details.isEmpty {
                        Text(details)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let hours = store.hours {
                        OpenStatusLabel(hours: hours)
                    }
                }
                Spacer(minLength: 0)
                CrossButton(title: "Fermer", filled: true) { dismiss() }
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("closeQuickSheet")
            }

            StoreSiteButton(store: store, request: $browser)

            HStack(spacing: 10) {
                if let url = store.directionsURL {
                    Link(destination: url) {
                        ActionTileLabel(title: "Itinéraire", systemImage: "arrow.triangle.turn.up.right.diamond")
                    }
                }
                Button {
                    model.toggleFavorite(store)
                } label: {
                    ActionTileLabel(title: "Favori", systemImage: favorite ? "star.fill" : "star")
                }
                .accessibilityLabel(favorite ? "Retirer de mes magasins" : "Ajouter à mes magasins")
                Button(action: onOpenDetail) {
                    ActionTileLabel(title: "Fiche et prix", systemImage: "list.bullet")
                }
                .accessibilityIdentifier("storeQuickDetail")
            }
            .buttonStyle(PressStyle())
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .storeBrowser($browser, store: store)
    }
}
