import AppKit
import AutoWallpaperCore
import CoreLocation
import MapKit
import SwiftUI

struct LocationSelectionResult: Sendable {
    let label: String
    let formattedAddress: String
    let coordinate: GeoCoordinate
    let radiusMeters: Double
}

@MainActor
final class MapSearchCompleter: NSObject, ObservableObject, @preconcurrency MKLocalSearchCompleterDelegate {
    @Published var suggestions: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func updateQuery(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            suggestions = []
            completer.queryFragment = ""
        } else {
            completer.queryFragment = trimmed
        }
    }

    func clear() {
        suggestions = []
        completer.queryFragment = ""
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        suggestions = Array(completer.results.prefix(6))
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        suggestions = []
    }
}

// MARK: - Native AppKit MKMapView Wrapper (100% reliable click-to-pin & draggable marker on macOS)

struct NativeInteractiveMapView: NSViewRepresentable {
    var selectedCoordinate: GeoCoordinate?
    var selectedLabel: String
    var radiusMeters: Double
    var showRadiusControl: Bool
    var isNegated: Bool
    var focusRequestID: Int
    var focusCenter: GeoCoordinate?
    var focusSpanMeters: Double
    var onPickCoordinate: (GeoCoordinate) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.mapType = .standard
        mapView.showsCompass = true
        mapView.showsZoomControls = true
        mapView.showsScale = true
        mapView.showsUserLocation = true
        mapView.pointOfInterestFilter = .includingAll

        // Single-click gesture to place/move pin anywhere on the map (works alongside pan & zoom).
        let clickGesture = NSClickGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleMapClick(_:))
        )
        clickGesture.numberOfClicksRequired = 1
        clickGesture.delaysPrimaryMouseButtonEvents = false
        clickGesture.delegate = context.coordinator
        mapView.addGestureRecognizer(clickGesture)

        context.coordinator.mapView = mapView
        updateOverlayAndPin(on: mapView, coordinator: context.coordinator)
        if let center = focusCenter ?? selectedCoordinate {
            context.coordinator.lastFocusRequestID = focusRequestID
            let region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
                latitudinalMeters: max(focusSpanMeters, 800),
                longitudinalMeters: max(focusSpanMeters, 800)
            )
            mapView.setRegion(region, animated: false)
        }
        return mapView
    }

    func updateNSView(_ mapView: MKMapView, context: Context) {
        context.coordinator.parent = self
        updateOverlayAndPin(on: mapView, coordinator: context.coordinator)

        if focusRequestID != context.coordinator.lastFocusRequestID,
           let center = focusCenter ?? selectedCoordinate {
            context.coordinator.lastFocusRequestID = focusRequestID
            let region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
                latitudinalMeters: max(focusSpanMeters, 800),
                longitudinalMeters: max(focusSpanMeters, 800)
            )
            mapView.setRegion(region, animated: true)
        }
    }

    private func updateOverlayAndPin(on mapView: MKMapView, coordinator: Coordinator) {
        let coordChanged = coordinator.lastPinCoordinate != selectedCoordinate
        let labelChanged = coordinator.lastPinLabel != selectedLabel
        let circleChanged = coordChanged
            || coordinator.lastRadius != radiusMeters
            || coordinator.lastShowRadius != showRadiusControl
            || coordinator.lastIsNegated != isNegated

        if coordChanged || labelChanged {
            coordinator.lastPinCoordinate = selectedCoordinate
            coordinator.lastPinLabel = selectedLabel

            let existingAnnotations = mapView.annotations.filter { !($0 is MKUserLocation) }
            mapView.removeAnnotations(existingAnnotations)

            if let coord = selectedCoordinate {
                let pin = MKPointAnnotation()
                pin.coordinate = CLLocationCoordinate2D(latitude: coord.latitude, longitude: coord.longitude)
                pin.title = selectedLabel.isEmpty ? L10n.t("mapPicker.selectedPin") : selectedLabel
                mapView.addAnnotation(pin)
            }
        }

        if circleChanged {
            coordinator.lastRadius = radiusMeters
            coordinator.lastShowRadius = showRadiusControl
            coordinator.lastIsNegated = isNegated

            mapView.removeOverlays(mapView.overlays)
            if showRadiusControl, let coord = selectedCoordinate {
                let circle = MKCircle(
                    center: CLLocationCoordinate2D(latitude: coord.latitude, longitude: coord.longitude),
                    radius: radiusMeters
                )
                mapView.addOverlay(circle)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, NSGestureRecognizerDelegate {
        var parent: NativeInteractiveMapView
        weak var mapView: MKMapView?
        var lastFocusRequestID: Int = -1
        var lastPinCoordinate: GeoCoordinate?
        var lastPinLabel: String = ""
        var lastRadius: Double = -1
        var lastShowRadius: Bool = false
        var lastIsNegated: Bool = false

        init(parent: NativeInteractiveMapView) {
            self.parent = parent
        }

        @objc func handleMapClick(_ recognizer: NSClickGestureRecognizer) {
            guard recognizer.state == .ended, let mapView else { return }
            let point = recognizer.location(in: mapView)

            // Ignore clicks on built-in map controls (zoom +/- buttons, compass, scale) or existing pin views
            if let hitView = mapView.hitTest(point) {
                var current: NSView? = hitView
                while let view = current, view !== mapView {
                    let cls = NSStringFromClass(type(of: view))
                    if view is NSControl
                        || view is MKAnnotationView
                        || cls.contains("Zoom")
                        || cls.contains("Compass")
                        || cls.contains("Control") {
                        return
                    }
                    current = view.superview
                }
            }

            let clCoord = mapView.convert(point, toCoordinateFrom: mapView)
            guard CLLocationCoordinate2DIsValid(clCoord) else { return }
            let picked = GeoCoordinate(latitude: clCoord.latitude, longitude: clCoord.longitude)
            parent.onPickCoordinate(picked)
        }

        func gestureRecognizer(
            _ gestureRecognizer: NSGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer
        ) -> Bool {
            // Allow single-click alongside pan/zoom gestures, but wait if it's a double-click zoom.
            if let otherClick = otherGestureRecognizer as? NSClickGestureRecognizer,
               otherClick.numberOfClicksRequired > 1 {
                return false
            }
            return true
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            guard !(annotation is MKUserLocation) else { return nil }
            let identifier = "AutoWallpaperPin"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            view.annotation = annotation
            view.canShowCallout = true
            view.isDraggable = true
            view.markerTintColor = parent.isNegated ? .systemOrange : .systemRed
            view.glyphImage = NSImage(systemSymbolName: "mappin", accessibilityDescription: nil)
            return view
        }

        func mapView(
            _ mapView: MKMapView,
            annotationView view: MKAnnotationView,
            didChange newState: MKAnnotationView.DragState,
            fromOldState oldState: MKAnnotationView.DragState
        ) {
            if newState == .ending || newState == .none,
               let coord = view.annotation?.coordinate,
               CLLocationCoordinate2DIsValid(coord) {
                let picked = GeoCoordinate(latitude: coord.latitude, longitude: coord.longitude)
                if picked != lastPinCoordinate {
                    parent.onPickCoordinate(picked)
                }
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            if let circle = overlay as? MKCircle {
                let renderer = MKCircleRenderer(circle: circle)
                let color: NSColor = parent.isNegated ? .systemOrange : .controlAccentColor
                renderer.fillColor = color.withAlphaComponent(0.18)
                renderer.strokeColor = color
                renderer.lineWidth = 2.0
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}

// MARK: - Location Picker Sheet

struct LocationPickerSheet: View {
    @ObservedObject var scheduler: WallpaperScheduler
    let initialLabel: String
    let initialAddress: String
    let initialCoordinate: GeoCoordinate?
    let initialRadiusMeters: Double
    let showRadiusControl: Bool
    let isNegated: Bool
    let onConfirm: (LocationSelectionResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var searchCompleter = MapSearchCompleter()

    @State private var searchText: String = ""
    @State private var isSearching: Bool = false
    @State private var isResolvingAddress: Bool = false
    @State private var selectedCoordinate: GeoCoordinate?
    @State private var selectedLabel: String = ""
    @State private var selectedAddress: String = ""
    @State private var radiusMeters: Double = 1000
    @State private var focusRequestID: Int = 0
    @State private var focusCenter: GeoCoordinate?
    @State private var focusSpanMeters: Double = 3200
    @State private var searchError: String?

    init(
        scheduler: WallpaperScheduler,
        initialLabel: String = "",
        initialAddress: String = "",
        initialCoordinate: GeoCoordinate? = nil,
        initialRadiusMeters: Double = 1000,
        showRadiusControl: Bool = true,
        isNegated: Bool = false,
        onConfirm: @escaping (LocationSelectionResult) -> Void
    ) {
        self.scheduler = scheduler
        self.initialLabel = initialLabel
        self.initialAddress = initialAddress
        self.initialCoordinate = initialCoordinate
        self.initialRadiusMeters = max(100, initialRadiusMeters)
        self.showRadiusControl = showRadiusControl
        self.isNegated = isNegated
        self.onConfirm = onConfirm
    }

    var body: some View {
        let _ = scheduler.languageRevision
        VStack(spacing: 0) {
            // Header
            HStack {
                Label(L10n.t("mapPicker.title"), systemImage: "map")
                    .font(.headline)
                Spacer()
                Text(L10n.t("mapPicker.clickHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField(L10n.t("mapPicker.searchPlaceholder"), text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: searchText) { _, newValue in
                        searchError = nil
                        searchCompleter.updateQuery(newValue)
                    }
                    .onSubmit {
                        runFreeTextSearch()
                    }

                Button {
                    runFreeTextSearch()
                } label: {
                    if isSearching {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(L10n.t("mapPicker.searchAction"))
                    }
                }
                .controlSize(.regular)
                .disabled(isSearching || searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    centerOnCurrentLocation()
                } label: {
                    Label(L10n.t("mapPicker.myLocation"), systemImage: "location.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            // Interactive Native Map Area with floating autocomplete suggestions
            ZStack(alignment: .top) {
                NativeInteractiveMapView(
                    selectedCoordinate: selectedCoordinate,
                    selectedLabel: selectedLabel,
                    radiusMeters: radiusMeters,
                    showRadiusControl: showRadiusControl,
                    isNegated: isNegated,
                    focusRequestID: focusRequestID,
                    focusCenter: focusCenter,
                    focusSpanMeters: focusSpanMeters
                ) { picked in
                    searchCompleter.clear()
                    searchError = nil
                    selectedCoordinate = picked
                    reverseGeocode(coord: picked)
                }

                // Live search suggestions dropdown
                if !searchCompleter.suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(searchCompleter.suggestions.enumerated()), id: \.offset) { idx, item in
                            Button {
                                selectCompletion(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.callout.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if !item.subtitle.isEmpty {
                                        Text(item.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if idx < searchCompleter.suggestions.count - 1 {
                                Divider()
                            }
                        }
                    }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }

                if let searchError {
                    Text(searchError)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.red.opacity(0.85), in: Capsule())
                        .padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Footer: Selection details + Radius control + Confirm/Cancel
            VStack(alignment: .leading, spacing: 10) {
                if showRadiusControl {
                    HStack(spacing: 10) {
                        Text(L10n.t("mapPicker.radiusLabel"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .fixedSize()

                        Slider(value: $radiusMeters, in: 100...10000, step: 100)

                        Text(formatRadius(radiusMeters))
                            .font(.caption.monospacedDigit().weight(.medium))
                            .frame(width: 58, alignment: .trailing)

                        HStack(spacing: 4) {
                            ForEach([200.0, 500.0, 1000.0, 3000.0, 10000.0], id: \.self) { preset in
                                Button(formatRadius(preset)) {
                                    radiusMeters = preset
                                    if let coord = selectedCoordinate {
                                        focusMap(on: coord, radius: preset)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let coord = selectedCoordinate {
                            HStack(spacing: 6) {
                                Text(selectedAddress.isEmpty ? (selectedLabel.isEmpty ? coord.formattedString : selectedLabel) : selectedAddress)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                if isResolvingAddress {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            Text(L10n.f("env.coordsPrefix", coord.formattedString))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            Text(L10n.t("mapPicker.noSelection"))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 8)

                    Button(L10n.t("action.cancel")) {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)

                    Button(L10n.t("mapPicker.confirm")) {
                        guard let coord = selectedCoordinate else { return }
                        let finalAddress = selectedAddress.isEmpty ? (selectedLabel.isEmpty ? coord.formattedString : selectedLabel) : selectedAddress
                        let finalLabel = selectedLabel.isEmpty ? finalAddress : selectedLabel
                        onConfirm(LocationSelectionResult(
                            label: finalLabel,
                            formattedAddress: finalAddress,
                            coordinate: coord,
                            radiusMeters: radiusMeters
                        ))
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedCoordinate == nil)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .frame(width: 760, height: 580)
        .onAppear {
            selectedLabel = initialLabel
            selectedAddress = initialAddress
            radiusMeters = initialRadiusMeters
            if let coord = initialCoordinate ?? scheduler.currentSnapshot.coordinate {
                selectedCoordinate = initialCoordinate
                focusMap(on: coord, radius: showRadiusControl ? initialRadiusMeters : 2500)
                if initialCoordinate != nil && initialAddress.isEmpty {
                    reverseGeocode(coord: coord)
                }
            } else {
                let fallback = GeoCoordinate(latitude: 31.2304, longitude: 121.4737)
                focusCenter = fallback
                focusSpanMeters = 600_000
                focusRequestID += 1
            }
        }
    }

    // MARK: - Actions

    private func focusMap(on coord: GeoCoordinate, radius: Double) {
        focusCenter = coord
        focusSpanMeters = max(radius * 3.4, 900)
        focusRequestID += 1
    }

    private func centerOnCurrentLocation() {
        searchCompleter.clear()
        if let current = scheduler.currentSnapshot.coordinate {
            selectedCoordinate = current
            if let addr = scheduler.currentSnapshot.addressText, !addr.isEmpty {
                selectedAddress = addr
                if selectedLabel.isEmpty { selectedLabel = addr }
            } else {
                reverseGeocode(coord: current)
            }
            focusMap(on: current, radius: showRadiusControl ? radiusMeters : 2000)
        } else {
            scheduler.requestLocationAccessAndRefresh()
            searchError = L10n.t("editor.loc.fetchingCurrent")
        }
    }

    private func selectCompletion(_ completion: MKLocalSearchCompletion) {
        searchCompleter.clear()
        searchText = completion.title
        isSearching = true
        searchError = nil

        let request = MKLocalSearch.Request(completion: completion)
        Task {
            do {
                let response = try await MKLocalSearch(request: request).start()
                if let item = response.mapItems.first {
                    applyMapItem(item, fallbackName: completion.title)
                } else {
                    searchError = L10n.t("locErr.notFound")
                }
            } catch {
                searchError = L10n.f("editor.loc.geocodeFailed", error.localizedDescription)
            }
            isSearching = false
        }
    }

    private func runFreeTextSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        searchCompleter.clear()
        isSearching = true
        searchError = nil

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        Task {
            do {
                let response = try await MKLocalSearch(request: request).start()
                if let item = response.mapItems.first {
                    applyMapItem(item, fallbackName: query)
                } else {
                    searchError = L10n.t("locErr.notFound")
                }
            } catch {
                searchError = L10n.f("editor.loc.geocodeFailed", error.localizedDescription)
            }
            isSearching = false
        }
    }

    private func applyMapItem(_ item: MKMapItem, fallbackName: String) {
        let clCoord = item.placemark.coordinate
        let coord = GeoCoordinate(latitude: clCoord.latitude, longitude: clCoord.longitude)
        selectedCoordinate = coord
        selectedLabel = item.name ?? fallbackName
        selectedAddress = formatPlacemark(item.placemark)
        if selectedAddress.isEmpty {
            selectedAddress = fallbackName
        }
        focusMap(on: coord, radius: showRadiusControl ? radiusMeters : 2500)
    }

    private func reverseGeocode(coord: GeoCoordinate) {
        isResolvingAddress = true
        let location = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        Task {
            let geocoder = CLGeocoder()
            if let placemark = try? await geocoder.reverseGeocodeLocation(location).first {
                let formatted = formatPlacemark(placemark)
                if !formatted.isEmpty {
                    selectedAddress = formatted
                    selectedLabel = placemark.name ?? placemark.locality ?? formatted
                }
            }
            isResolvingAddress = false
        }
    }

    private func formatPlacemark(_ p: CLPlacemark) -> String {
        let components: [String?] = [
            p.country,
            p.administrativeArea,
            p.locality,
            p.subLocality,
            p.thoroughfare,
            p.name
        ]
        var result: [String] = []
        for comp in components {
            guard let text = comp?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            if !result.contains(where: { $0.contains(text) || text.contains($0) }) {
                result.append(text)
            } else if let idx = result.firstIndex(where: { text.contains($0) && text.count > $0.count }) {
                result[idx] = text
            }
        }
        return result.joined(separator: " ")
    }

    private func formatRadius(_ meters: Double) -> String {
        if meters >= 1000 {
            let km = meters / 1000.0
            return km.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(km)) km"
                : String(format: "%.1f km", km)
        }
        return "\(Int(meters)) m"
    }
}
