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

    /// Zone centrée sur `center` qui contient tous les points (au moins 1,2 km de côté).
    static func region(around center: CLLocationCoordinate2D, covering points: [CLLocationCoordinate2D],
                       size: CGSize) -> MKCoordinateRegion {
        let here = CLLocation(latitude: center.latitude, longitude: center.longitude)
        let farthest = points.map { here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) }.max() ?? 0
        // Un peu de marge : un repère au bord reste entier.
        let height = max(farthest * 2.4, 1200)
        let width = height * max(size.width / max(size.height, 1), 0.5)
        return MKCoordinateRegion(center: center, latitudinalMeters: height, longitudinalMeters: width)
    }
}
