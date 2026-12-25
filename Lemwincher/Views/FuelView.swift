import SwiftUI
import MapKit

/// Prix des carburants autour de soi (données officielles prix-carburants.gouv.fr).
struct FuelView: View {
    @Environment(AppModel.self) private var model
    @State private var sortByDistance = false
    @State private var showMap = false
    @State private var opened: FuelStation?

    var body: some View {
        @Bindable var bindable = model
        let fuel = model.settings.fuelType
        let reference = model.referenceLocation
        let ranked = FuelStats.ranked(model.fuelStations, fuel: fuel)
        let list = sortByDistance ? Self.sortedByDistance(ranked, from: reference) : ranked

        List {
            if let best = ranked.first, let price = best.price(for: fuel)?.value {
                Section {
                    if let center = reference?.coordinate {
                        Button {
                            showMap = true
                        } label: {
                            mapCard(ranked, fuel: fuel, center: center)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("Carte des stations")
                        .accessibilityIdentifier("fuelMap")
                        .clearListRow(top: 0, bottom: 6)
                    }
                    summary(best: best, price: price, ranked: ranked, fuel: fuel)
                        .clearListRow(top: 6, bottom: 0)
                }
            }

            Section {
                if model.fuelLoading && ranked.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Chargement des prix…").foregroundStyle(.secondary)
                    }
                }
                if let error = model.fuelError {
                    TroubleLabel(text: error)
                } else if !model.fuelLoading && ranked.isEmpty {
                    Text("Aucun prix récent de \(fuel.label) à moins de \(Int(min(max(model.settings.radiusKm, 5), 20))) km.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(list.enumerated()), id: \.element.id) { index, station in
                    NavigationLink {
                        FuelStationDetailView(station: station)
                    } label: {
                        FuelStationRow(station: station,
                                       fuel: fuel,
                                       distance: reference.map { station.location.distance(from: $0) },
                                       cheapest: station.id == ranked.first?.id)
                    }
                    .accessibilityIdentifier(index == 0 ? "fuelStationFirst" : "fuelStation")
                }
            } header: {
                Picker("Tri", selection: $sortByDistance) {
                    Text("Moins chères").tag(false)
                    Text("Plus proches").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.bottom, 6)
            } footer: {
                Text("Prix officiels des stations (prix-carburants.gouv.fr)\(model.fuelUpdated.map { ", chargés " + Fmt.ago($0) } ?? "").")
            }
        }
        .startsAtTop()
        // Toujours sous la main, et d'un bord à l'autre de l'écran (une ligne de liste couperait la dernière puce).
        .safeAreaBar(edge: .top) {
            FuelTypePicker(selection: $bindable.state.settings.fuelType)
                .padding(.vertical, 6)
        }
        .navigationTitle("Carburants")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showMap) { FuelMapView() }
        .navigationDestination(item: $opened) { FuelStationDetailView(station: $0) }
        .task { await model.refreshFuel() }
        .refreshable { await model.refreshFuel(force: true) }
    }

    static func sortedByDistance(_ stations: [FuelStation], from reference: CLLocation?) -> [FuelStation] {
        guard let reference else { return stations }
        return stations.sorted { $0.location.distance(from: reference) < $1.location.distance(from: reference) }
    }

    /// La moins chère est toujours sur la carte, avec les stations les plus proches.
    private func mapCard(_ ranked: [FuelStation], fuel: FuelType, center: CLLocationCoordinate2D) -> some View {
        let nearest = Self.sortedByDistance(ranked, from: model.referenceLocation).prefix(10)
        let points = (ranked.prefix(1) + nearest).map(\.coordinate)
        let region = MapPins.region(around: center, covering: points, size: MapPins.cardSize)
        let shown = MapPins.spread(ranked, in: region, size: MapPins.cardSize, pin: FuelPin.space, coordinate: \.coordinate)
        return MapCard(region: region) {
            HomeMapContent(settings: model.settings, pins: shown.map(\.coordinate), region: region)
            ForEach(shown) { station in
                Annotation(station.title, coordinate: station.coordinate) {
                    FuelPin(price: station.price(for: fuel)?.value ?? 0, cheapest: station.id == ranked.first?.id)
                }
                .annotationTitles(.hidden)
            }
        }
    }

    private func summary(best: FuelStation, price: Double, ranked: [FuelStation], fuel: FuelType) -> some View {
        let saving = FuelStats.average(ranked, fuel: fuel).map { FuelStats.savings(price: price, reference: $0) } ?? 0
        return Button {
            opened = best
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(fuel.label) le moins cher")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(Fmt.fuel(price))
                    .font(.title.weight(.semibold).monospacedDigit())
                Text(Fmt.join(best.title, model.referenceLocation.map { Fmt.distance(best.location.distance(from: $0)) }))
                    .font(.subheadline)
                if saving >= 0.5 {
                    Text("\(Fmt.price(saving, "EUR")) de moins que la moyenne pour 50\(Fmt.nbsp)L")
                        .font(.footnote)
                        .foregroundStyle(Color.brand)
                }
            }
            .foregroundStyle(Color.primary)
            .card()
        }
        .buttonStyle(PressStyle())
    }
}

/// Prix d'une station sur la carte ; la moins chère est en vert.
struct FuelPin: View {
    /// Place d'une étiquette, avec un peu d'air autour.
    static let space = CGSize(width: 58, height: 34)

    let price: Double
    let cheapest: Bool

    var body: some View {
        Text(Fmt.fuel(price, symbol: false))
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(cheapest ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(cheapest ? Color.brandFill : Look.surface, in: .capsule)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
    }
}

/// La grande carte des stations : un prix touché ouvre la fiche de la station.
struct FuelMapView: View {
    @Environment(AppModel.self) private var model
    @State private var camera: MapCameraPosition
    @State private var region: MKCoordinateRegion?
    @State private var selectedID: Int?

    init() {
        let model = AppModel.shared
        let ranked = FuelStats.ranked(model.fuelStations, fuel: model.settings.fuelType)
        let start = MapPins.start(around: model.referenceLocation, covering: ranked.map(\.coordinate))
        _region = State(initialValue: start)
        _camera = State(initialValue: start.map { .region($0) } ?? .automatic)
    }

    var body: some View {
        let fuel = model.settings.fuelType
        let ranked = FuelStats.ranked(model.fuelStations, fuel: fuel)
        GeometryReader { proxy in
            let shown = region.map {
                MapPins.spread(ranked, in: $0, size: proxy.size, pin: FuelPin.space, coordinate: \.coordinate)
            } ?? []
            Map(position: $camera, selection: $selectedID) {
                HomeMapContent(settings: model.settings, pins: shown.map(\.coordinate), region: region, size: proxy.size)
                ForEach(shown) { station in
                    Annotation(station.title, coordinate: station.coordinate) {
                        FuelPin(price: station.price(for: fuel)?.value ?? 0, cheapest: station.id == ranked.first?.id)
                    }
                    .annotationTitles(.hidden)
                    .tag(station.id)
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .onMapCameraChange(frequency: .onEnd) { region = $0.region }
        }
        .navigationTitle("\(fuel.label) autour de moi")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: Binding(
            get: { selectedID.flatMap { id in model.fuelStations.first { $0.id == id } } },
            set: { selectedID = $0?.id }
        )) { station in
            FuelStationDetailView(station: station)
        }
    }
}

/// Choix du carburant : puces défilantes.
struct FuelTypePicker: View {
    @Binding var selection: FuelType

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(FuelType.allCases) { fuel in
                        Chip(title: fuel.label, selected: selection == fuel) { selection = fuel }
                            .id(fuel)
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollIndicators(.hidden)
            // Le carburant choisi est visible, même en bout de barre (GPLc).
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
    }
}

struct FuelStationRow: View {
    let station: FuelStation
    let fuel: FuelType
    let distance: Double?
    let cheapest: Bool

    var body: some View {
        let price = station.price(for: fuel)
        HStack(spacing: 12) {
            StoreLogo(url: station.logoURL, systemImage: "fuelpump", chainKey: station.brand)
            VStack(alignment: .leading, spacing: 2) {
                Text(station.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(Fmt.join(distance.map { Fmt.distance($0) },
                              station.isHighway ? "autoroute" : nil,
                              price?.updated.map { Fmt.ago($0) }))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let price {
                Text(Fmt.fuel(price.value))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(cheapest ? Color.brand : Color.primary)
                    .fixedSize()
            }
        }
    }
}

/// Fiche d'une station : ses prix, ses services, l'itinéraire.
struct FuelStationDetailView: View {
    @Environment(AppModel.self) private var model
    let station: FuelStation
    @State private var showExpense = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    MapCard(region: MapPins.region(around: station.coordinate, covering: [], size: MapPins.cardSize), expands: false) {
                        Marker(station.title, systemImage: "fuelpump.fill", coordinate: station.coordinate)
                            .tint(Color.brandFill)
                        UserAnnotation()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(station.title).font(.title2.bold())
                        Text(Fmt.join(station.fullAddress,
                                      model.referenceLocation.map { Fmt.distance(station.location.distance(from: $0)) }))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        if let url = station.directionsURL {
                            Link(destination: url) {
                                ActionTileLabel(title: "Itinéraire", systemImage: "arrow.triangle.turn.up.right.diamond")
                            }
                        }
                        Button {
                            showExpense = true
                        } label: {
                            ActionTileLabel(title: "Ajouter le plein", systemImage: "eurosign.circle")
                        }
                    }
                    .buttonStyle(PressStyle())
                }
                .clearListRow(top: 0, bottom: 0)
            }

            Section("Prix au litre") {
                ForEach(FuelType.allCases) { fuel in
                    if let price = station.price(for: fuel) {
                        LabeledContent {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Fmt.fuel(price.value))
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(Color.primary)
                                if station.shortages.contains(fuel) {
                                    Text("En rupture").font(.caption).foregroundStyle(.red)
                                } else if let updated = price.updated {
                                    Text(Fmt.ago(updated)).font(.caption)
                                }
                            }
                        } label: {
                            Text(fuel.label)
                        }
                    }
                }
            }

            let services = (station.open24h ? ["Paiement par carte 24 h/24"] : [])
                + (station.isHighway ? ["Station d'autoroute"] : []) + station.services
            if !services.isEmpty {
                Section("Services") {
                    ForEach(services, id: \.self) { Text($0) }
                }
            }
        }
        .startsAtTop()
        .navigationTitle(station.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showExpense) {
            ExpenseEditor(expense: nil,
                          prefill: Expense(amount: 0,
                                           date: Date(),
                                           storeName: station.title,
                                           category: .fuel,
                                           note: model.settings.fuelType.label))
        }
    }
}
