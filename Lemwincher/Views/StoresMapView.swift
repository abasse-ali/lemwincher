import SwiftUI
import MapKit

/// Un magasin sur la carte : son logo dans un rond ; une étoile pour les favoris.
struct StorePin: View {
    let store: Store
    var favorite = false
    var selected = false

    var body: some View {
        MapDisc(selected: selected) {
            StoreLogo(url: store.displayLogoURL, size: 26, chainKey: store.chainKey)
                .clipShape(.circle)
        }
        .overlay(alignment: .topTrailing) {
            if favorite {
                Image(systemName: "star.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(Color.brandFill, in: .circle)
                    .offset(x: 3, y: -3)
            }
        }
    }
}

/// Rond posé sur une carte.
struct MapDisc<Content: View>: View {
    var selected = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(width: 34, height: 34)
            .background(Look.surface, in: .circle)
            .overlay(Circle().strokeBorder(selected ? Color.brand : Color.primary.opacity(0.12), lineWidth: selected ? 2.5 : 1))
            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
            .scaleEffect(selected ? 1.25 : 1)
            .animation(.snappy, value: selected)
    }
}

/// Position de l'iPhone et domicile, s'il sert de point de départ. Un repère au même endroit passe avant le domicile :
/// le magasin en bas de chez soi reste visible.
struct HomeMapContent: MapContent {
    let settings: AppSettings
    let pins: [CLLocationCoordinate2D]
    let region: MKCoordinateRegion?
    var size = MapPins.cardSize

    private var home: CLLocationCoordinate2D? {
        guard settings.useHome, let home = settings.home?.coordinate, let region,
              MapPins.isFree(home, among: pins, in: region, size: size, pin: CGSize(width: 34, height: 34)) else { return nil }
        return home
    }

    var body: some MapContent {
        UserAnnotation()
        if let home {
            Annotation("Domicile", coordinate: home) {
                MapDisc {
                    Image(systemName: "house.fill")
                        .font(.footnote)
                        .foregroundStyle(Color.brand)
                }
            }
            .annotationTitles(.hidden)
        }
    }
}

/// Une carte dans une page : on la regarde ; avec `expands`, la grande s'ouvre au toucher.
struct MapCard<Content: MapContent>: View {
    let region: MKCoordinateRegion
    var expands = true
    @MapContentBuilder var content: Content

    var body: some View {
        Map(position: .constant(.region(region)), interactionModes: []) {
            content
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .frame(height: MapPins.cardSize.height)
        .overlay(alignment: .bottomTrailing) {
            if expands {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular, in: .circle)
                    .padding(12)
            }
        }
        .clipShape(.rect(cornerRadius: Look.corner))
        .allowsHitTesting(false)
    }
}

/// Les magasins les plus proches, en haut d'« Autour de moi ».
struct StoresMapCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let center = model.referenceLocation?.coordinate {
            let region = MapPins.region(around: center, covering: model.visibleStores.prefix(8).map(\.coordinate),
                                        size: MapPins.cardSize)
            let shown = MapPins.spread(model.storesForMap, in: region, size: MapPins.cardSize,
                                       pin: CGSize(width: 40, height: 40), coordinate: \.coordinate)
            MapCard(region: region) {
                HomeMapContent(settings: model.settings, pins: shown.map(\.coordinate), region: region)
                ForEach(shown) { store in
                    Annotation(store.name, coordinate: store.coordinate) {
                        StorePin(store: store, favorite: model.isFavorite(store))
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
    }
}

/// La grande carte : un magasin touché ouvre sa fiche rapide.
struct StoresMapView: View {
    @Environment(AppModel.self) private var model
    /// Ouvre la fiche complète d'un magasin.
    let open: (Store) -> Void

    /// Cadrée dès le départ sur les magasins les plus proches : en « automatique », la carte se collerait sur le
    /// domicile, seul repère connu à cet instant, et y resterait.
    @State private var camera: MapCameraPosition
    @State private var region: MKCoordinateRegion?
    @State private var selectedID: String?

    init(open: @escaping (Store) -> Void) {
        self.open = open
        let model = AppModel.shared
        let start = MapPins.start(around: model.referenceLocation, covering: model.visibleStores.prefix(15).map(\.coordinate))
        _region = State(initialValue: start)
        _camera = State(initialValue: start.map { .region($0) } ?? .automatic)
    }

    var body: some View {
        GeometryReader { proxy in
            let shown = stores(in: proxy.size)
            Map(position: $camera, selection: $selectedID) {
                HomeMapContent(settings: model.settings, pins: shown.map(\.coordinate), region: region, size: proxy.size)
                ForEach(shown) { store in
                    Annotation(store.name, coordinate: store.coordinate) {
                        StorePin(store: store, favorite: model.isFavorite(store), selected: store.id == selectedID)
                    }
                    .tag(store.id)
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .onMapCameraChange(frequency: .onEnd) { region = $0.region }
        }
        .navigationTitle("Carte")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: selected) { store in
            StoreQuickSheet(store: store) {
                selectedID = nil
                // La fiche rapide se referme avant que la page complète s'ouvre.
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    open(store)
                }
            }
            .presentationDetents([.height(290), .medium])
            .presentationDragIndicator(.visible)
            .presentationBackgroundInteraction(.enabled(upThrough: .height(290)))
        }
    }

    /// Celui qu'on a choisi reste affiché même si la carte bouge.
    private func stores(in size: CGSize) -> [Store] {
        guard let region else { return [] }
        let all = model.storesForMap
        let first = all.filter { $0.id == selectedID }
        return MapPins.spread(first + all.filter { $0.id != selectedID }, in: region, size: size,
                              pin: CGSize(width: 42, height: 46), coordinate: \.coordinate)
    }

    private var selected: Binding<Store?> {
        Binding(get: { selectedID.flatMap { id in model.storesForMap.first { $0.id == id } } },
                set: { selectedID = $0?.id })
    }
}
