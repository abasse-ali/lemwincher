import MapKit

/// Ce qu'on montre sur une carte : jamais deux repères l'un sur l'autre. En s'approchant, les autres apparaissent.
enum MapPins {
    /// Taille d'une carte posée dans une page (`MapCard`) sur l'iPhone 15.
    static let cardSize = CGSize(width: 361, height: 210)

    /// `items` du plus important au moins important ; `pin` : place d'un repère sur une carte de taille `size`.
    static func spread<Item>(_ items: [Item], in region: MKCoordinateRegion, size: CGSize, pin: CGSize,
                             coordinate: (Item) -> CLLocationCoordinate2D) -> [Item] {
        guard size.width > 0, size.height > 0 else { return [] }
        let span = region.span
        var kept: [(item: Item, at: CLLocationCoordinate2D)] = []
        for item in items {
            let place = coordinate(item)
            guard abs(place.latitude - region.center.latitude) <= span.latitudeDelta / 2,
                  abs(place.longitude - region.center.longitude) <= span.longitudeDelta / 2 else { continue }
            if isFree(place, among: kept.map(\.at), in: region, size: size, pin: pin) { kept.append((item, place)) }
        }
        return kept.map(\.item)
    }

    /// Un repère à cet endroit n'en toucherait aucun autre.
    static func isFree(_ place: CLLocationCoordinate2D, among others: [CLLocationCoordinate2D],
                       in region: MKCoordinateRegion, size: CGSize, pin: CGSize) -> Bool {
        let latitudes = region.span.latitudeDelta * pin.height / max(size.height, 1)
        let longitudes = region.span.longitudeDelta * pin.width / max(size.width, 1)
        return !others.contains {
            abs($0.latitude - place.latitude) < latitudes && abs($0.longitude - place.longitude) < longitudes
        }
    }

    /// Ce que montre une grande carte en s'ouvrant (nil tant qu'on ne sait pas où l'on est).
    static func start(around center: CLLocation?, covering points: [CLLocationCoordinate2D]) -> MKCoordinateRegion? {
        center.map { region(around: $0.coordinate, covering: points, size: CGSize(width: 393, height: 640)) }
    }

    /// La plus petite zone centrée sur `center`, aux proportions de la carte, qui contient tous les points
    /// (au moins 1,2 km de haut).
    static func region(around center: CLLocationCoordinate2D, covering points: [CLLocationCoordinate2D],
                       size: CGSize) -> MKCoordinateRegion {
        let middle = MKMapPoint(center)
        let meters = MKMetersPerMapPointAtLatitude(center.latitude)
        let ratio = max(size.width / max(size.height, 1), 0.5)
        // Un peu de marge : un repère au bord reste entier.
        let margin = 2.4
        var height = 1200.0
        for point in points.map({ MKMapPoint($0) }) {
            height = max(height, abs(point.y - middle.y) * meters * margin, abs(point.x - middle.x) * meters * margin / ratio)
        }
        return MKCoordinateRegion(center: center, latitudinalMeters: height, longitudinalMeters: height * ratio)
    }
}
