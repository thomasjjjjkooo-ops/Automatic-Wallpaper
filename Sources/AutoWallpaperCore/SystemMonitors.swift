import AppKit
import CoreLocation
import Foundation
import IOKit.ps

// MARK: - Appearance Monitor

@MainActor
public final class AppearanceMonitor {
    private nonisolated(unsafe) var observer: NSObjectProtocol?
    public var onChange: ((AppearanceMode) -> Void)?

    public init() {}

    public static func currentAppearance() -> AppearanceMode {
        let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle")
        return (style?.lowercased() == "dark") ? .dark : .light
    }

    public func start() {
        stop()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onChange?(Self.currentAppearance())
            }
        }
    }

    public func stop() {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
            self.observer = nil
        }
    }

    deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }
}

// MARK: - Power Monitor

@MainActor
public final class PowerMonitor {
    private nonisolated(unsafe) var runLoopSource: CFRunLoopSource?
    public var onChange: ((PowerSource) -> Void)?

    public init() {}

    public static func currentPowerSource() -> PowerSource {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return .acPower
        }
        guard let providing = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String? else {
            return .acPower
        }
        if providing == kIOPSBatteryPowerValue {
            return .battery
        }
        return .acPower
    }

    public func start() {
        stop()
        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                monitor.onChange?(PowerMonitor.currentPowerSource())
            }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            self.runLoopSource = source
        }
    }

    public func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = nil
        }
    }

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }
}

// MARK: - Location Monitor & Geocoder

public enum LocationAuthState: String, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted

    public var isAuthorized: Bool {
        self == .authorized
    }

    public var displayName: String {
        switch self {
        case .notDetermined: return L10n.t("locAuth.notDetermined")
        case .authorized: return L10n.t("locAuth.authorized")
        case .denied: return L10n.t("locAuth.denied")
        case .restricted: return L10n.t("locAuth.restricted")
        }
    }
}

@MainActor
public final class LocationMonitor: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastGeocodedCoordinate: GeoCoordinate?

    public private(set) var authState: LocationAuthState = .notDetermined
    public private(set) var lastCoordinate: GeoCoordinate?
    public private(set) var lastAddressText: String?
    public private(set) var lastError: String?

    public var onUpdate: ((GeoCoordinate?, String?, LocationAuthState, String?) -> Void)?

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 200
        authState = Self.mapStatus(manager.authorizationStatus)
    }

    public func requestPermissionAndStart() {
        authState = Self.mapStatus(manager.authorizationStatus)
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        if authState.isAuthorized {
            manager.startMonitoringSignificantLocationChanges()
            manager.requestLocation()
        }
        onUpdate?(lastCoordinate, lastAddressText, authState, lastError)
    }

    public func refreshLocation() {
        authState = Self.mapStatus(manager.authorizationStatus)
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
            return
        }
        if authState.isAuthorized {
            lastError = nil
            manager.requestLocation()
        } else {
            lastError = L10n.t("locErr.noPermission")
            onUpdate?(lastCoordinate, lastAddressText, authState, lastError)
        }
    }

    public func stop() {
        manager.stopMonitoringSignificantLocationChanges()
        manager.stopUpdatingLocation()
    }

    public func geocodeAddress(_ query: String) async throws -> (coordinate: GeoCoordinate, formattedAddress: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "LocationMonitor", code: 1, userInfo: [NSLocalizedDescriptionKey: L10n.t("locErr.emptyQuery")])
        }
        let localGeocoder = CLGeocoder()
        let placemarks = try await localGeocoder.geocodeAddressString(trimmed)
        guard let first = placemarks.first, let location = first.location else {
            throw NSError(domain: "LocationMonitor", code: 2, userInfo: [NSLocalizedDescriptionKey: L10n.t("locErr.notFound")])
        }
        let coord = GeoCoordinate(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        let formatted = Self.formatPlacemark(first)
        return (coord, formatted.isEmpty ? trimmed : formatted)
    }

    // MARK: CLLocationManagerDelegate

    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authState = Self.mapStatus(manager.authorizationStatus)
        if authState.isAuthorized {
            lastError = nil
            manager.startMonitoringSignificantLocationChanges()
            manager.requestLocation()
        }
        onUpdate?(lastCoordinate, lastAddressText, authState, lastError)
    }

    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        let coord = GeoCoordinate(
            latitude: latest.coordinate.latitude,
            longitude: latest.coordinate.longitude
        )
        lastCoordinate = coord
        lastError = nil

        let shouldGeocode: Bool
        if let prev = lastGeocodedCoordinate {
            shouldGeocode = RuleEvaluator.haversineDistanceMeters(from: prev, to: coord) > 150
        } else {
            shouldGeocode = true
        }

        if shouldGeocode {
            lastGeocodedCoordinate = coord
            reverseGeocode(location: latest)
        } else {
            onUpdate?(lastCoordinate, lastAddressText, authState, lastError)
        }
    }

    public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        lastError = L10n.f("locErr.failed", error.localizedDescription)
        onUpdate?(lastCoordinate, lastAddressText, authState, lastError)
    }

    private func reverseGeocode(location: CLLocation) {
        geocoder.cancelGeocode()
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let placemark = placemarks?.first {
                    let formatted = Self.formatPlacemark(placemark)
                    if !formatted.isEmpty {
                        self.lastAddressText = formatted
                    }
                }
                self.onUpdate?(self.lastCoordinate, self.lastAddressText, self.authState, self.lastError)
            }
        }
    }

    private static func mapStatus(_ status: CLAuthorizationStatus) -> LocationAuthState {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .restricted:
            return .restricted
        case .denied:
            return .denied
        case .authorizedAlways, .authorized:
            return .authorized
        @unknown default:
            return .notDetermined
        }
    }

    private static func formatPlacemark(_ p: CLPlacemark) -> String {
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
}
