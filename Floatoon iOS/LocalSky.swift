import SwiftUI
import CoreLocation
import Combine

struct SkyConditions: Equatable {
    enum Fall { case none, rain, snow }
    var fall: Fall = .none
    var storms = false
}

struct LocalForecast: Decodable {
    struct Current: Decodable { let weather_code, is_day: Int }
    struct Daily: Decodable { let sunrise, sunset: [Double?] }
    struct Hourly: Decodable { let time: [Double]; let weather_code: [Int] }
    let current: Current
    let daily: Daily
    let hourly: Hourly

    func daylight(_ now: Double) -> Bool {
        let events = daily.sunrise.compactMap { $0 }.map { ($0, true) }
            + daily.sunset.compactMap { $0 }.map { ($0, false) }
        return events.filter { $0.0 <= now }.max { $0.0 < $1.0 }?.1 ?? (current.is_day == 1)
    }

    func conditions(_ now: Double) -> SkyConditions {
        let code = current.weather_code
        let storm = code >= 95 || zip(hourly.time, hourly.weather_code).contains {
            $0 > now - 3600 && $0 <= now + 3600 && $1 >= 95
        }
        let snow = (71...77).contains(code) || code == 85 || code == 86
        let rain = (51...67).contains(code) || (80...82).contains(code) || code >= 95
        return SkyConditions(fall: snow ? .snow : rain ? .rain : .none, storms: storm)
    }
}

enum GameAppearance: String, CaseIterable {
    case system = "System", light = "Always Light", dark = "Always Dark"
    static let key = "Floatoon.appearance"
    func resolve(_ system: ColorScheme) -> ColorScheme {
        switch self {
        case .system: return system
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor final class LocalSky: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var conditions = SkyConditions()
    @Published private(set) var scheme: ColorScheme?
    @Published private(set) var status = ""
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "Floatoon.weather")
    @Published private(set) var asking = false
    private let manager = CLLocationManager()
    private var forecast: LocalForecast?
    private var requested = false
    private var locating = false
    private var request: Task<Void, Never>?
    private var active = false
    private var permitted: Bool {
        manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
    }

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.delegate = self
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: "Floatoon.weather")
        if !value {
            stop()
            conditions = SkyConditions()
            scheme = nil
            status = ""
        } else if manager.authorizationStatus == .notDetermined {
            asking = true
            manager.requestWhenInUseAuthorization()
        } else if permitted {
            beginIfNeeded()
        } else {
            setEnabled(false)
            status = "Allow location in iPhone or iPad Settings to use local weather."
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .notDetermined {
            if enabled && !asking { setEnabled(false) }
            return
        }
        asking = false
        if enabled { setEnabled(true) }
    }

    private func stop() {
        manager.stopUpdatingLocation()
        request?.cancel()
        request = nil
        locating = false
    }

    // Inactive interruptions (including permission sheets) are still the same session.
    func sceneChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            active = false
            stop()
            requested = false
        case .active:
            active = true
            if enabled && !permitted && !asking { setEnabled(false) }
            beginIfNeeded()
        default: break
        }
    }

    func applyForecast() {
        guard active, enabled, permitted, let forecast else { return }
        let now = Date().timeIntervalSince1970
        let theme: ColorScheme = forecast.daylight(now) ? .light : .dark
        let weather = forecast.conditions(now)
        if scheme != theme { scheme = theme }
        if conditions != weather { conditions = weather }
    }

    private func beginIfNeeded() {
        guard active, enabled, permitted else { return }
        applyForecast()
        guard !requested, !locating else { return }
        locating = true
        status = "Checking local weather…"
        manager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard locating else { return }
        locating = false
        status = "Location unavailable. Try again when you reopen the game."
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard active, enabled, permitted, locating, !requested else { return }
        locating = false
        guard let fix = locations.last, fix.horizontalAccuracy >= 0,
              abs(fix.timestamp.timeIntervalSinceNow) < 600 else {
            status = "Location unavailable. Try again when you reopen the game."
            return
        }
        let lat = (fix.coordinate.latitude * 10).rounded() / 10
        let lon = (fix.coordinate.longitude * 10).rounded() / 10
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=weather_code,is_day&daily=sunrise,sunset&hourly=weather_code&forecast_days=2&timezone=auto&timeformat=unixtime") else { return }
        requested = true
        request = Task {
            guard !Task.isCancelled else { return }
            do {
                let session = URLSession(configuration: .ephemeral)
                defer { session.finishTasksAndInvalidate() }
                let (data, _) = try await session.data(for: URLRequest(url: url, timeoutInterval: 15))
                let result = try JSONDecoder().decode(LocalForecast.self, from: data)
                guard !Task.isCancelled else { return }
                forecast = result
                status = ""
                applyForecast()
            } catch {
                guard !Task.isCancelled else { return }
                status = "Weather unavailable. Try again when you reopen the game."
            }
            request = nil
        }
    }
}
