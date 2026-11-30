import SwiftUI
import MapKit

/// The map panel: the request on top, a map with a marker per place, and the
/// same places listed underneath. Picking a row centers the map on it.
struct MapPanelView: View {
    let store: VisualSearchStore
    @State private var selectedPlaceID: MapPlace.ID?
    @State private var cameraPosition: MapCameraPosition = .automatic

    var body: some View {
        VStack(spacing: 0) {
            Text(store.mapQuery)
                .font(.headline)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            Map(position: $cameraPosition, selection: $selectedPlaceID) {
                ForEach(store.mapPlaces) { place in
                    Marker(place.name, coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
                        .tag(place.id)
                }
            }
            .frame(minHeight: 240)
            List(store.mapPlaces, selection: $selectedPlaceID) { place in
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).font(.body.bold())
                    Text(place.address).font(.caption).foregroundStyle(.secondary)
                }
                .contextMenu {
                    Button(String(localized: "Open in Maps")) { openInMaps(place) }
                    .help(String(localized: "Open this place in the Maps app"))
                }
            }
            .frame(minHeight: 120)
        }
        .onChange(of: store.mapRevision) { _, _ in
            selectedPlaceID = nil
            cameraPosition = .automatic
        }
        .onChange(of: selectedPlaceID) { _, newID in
            guard let place = store.mapPlaces.first(where: { $0.id == newID }) else { return }
            cameraPosition = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                latitudinalMeters: 1500,
                longitudinalMeters: 1500
            ))
        }
    }

    private func openInMaps(_ place: MapPlace) {
        let item = MKMapItem(location: CLLocation(latitude: place.latitude, longitude: place.longitude), address: MKAddress(fullAddress: place.address, shortAddress: nil))
        item.name = place.name
        item.openInMaps()
    }
}
