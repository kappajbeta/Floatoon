import SwiftUI
import CoreLocation
import Combine

struct SkyConditions: Equatable {
    enum Fall { case none, rain, snow }
    var fall: Fall = .none
    private let thunder: Bool
    var storms: Bool { fall == .rain && thunder }

    init(fall: Fall = .none, storms: Bool = false, lightningPercent: Double? = nil) {
        self.fall = fall
        // Open-Meteo's lightning potential (J/kg) is not a probability.
        thunder = lightningPercent.map { $0 > 50 && $0 <= 100 } ?? storms
    }
}

struct LocalForecast: Decodable {
    struct Current: Decodable { let weather_code, is_day: Int; let time: Double?; let lightning_probability: Double? }
    struct Daily: Decodable { let sunrise, sunset: [Double?] }
    struct Hourly: Decodable { let time: [Double]; let weather_code: [Int]; let lightning_probability: [Double?]? }
    let current: Current
    let daily: Daily
    let hourly: Hourly

    func daylight(_ now: Double) -> Bool {
        let events = daily.sunrise.compactMap { $0 }.map { ($0, true) }
            + daily.sunset.compactMap { $0 }.map { ($0, false) }
        return events.filter { $0.0 <= now }.max { $0.0 < $1.0 }?.1 ?? (current.is_day == 1)
    }

    func conditions(_ now: Double) -> SkyConditions {
        // Keep current observations until the first new hourly forecast.
        let hour = hourly.time.lastIndex { $0 <= now && $0 > (current.time ?? now) }
        let code = hour.flatMap { hourly.weather_code.indices.contains($0) ? hourly.weather_code[$0] : nil }
            ?? current.weather_code
        let storm = [95, 96, 97, 99].contains(code)
        let percent: Double?
        if let hour {
            percent = hourly.lightning_probability.flatMap { $0.indices.contains(hour) ? $0[hour] : nil }
        } else {
            percent = current.lightning_probability
        }
        let snow = (71...77).contains(code) || code == 85 || code == 86
        let rain = (51...67).contains(code) || (80...82).contains(code) || storm
        return SkyConditions(fall: snow ? .snow : rain ? .rain : .none, storms: storm, lightningPercent: percent)
    }
}

enum GameFeatures {
    static let localConditions = false
}

enum GameAppearance: String, CaseIterable {
    case system = "System", light = "Always Light", dark = "Always Dark", local = "Local Conditions"
    static let key = "Floatoon.appearance"
    static var available: [Self] {
        GameFeatures.localConditions ? allCases : [.system, .light, .dark]
    }
    func resolve(_ system: ColorScheme, local: ColorScheme?) -> ColorScheme {
        switch self {
        case .local: return local ?? system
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
    @Published private(set) var enabled = GameFeatures.localConditions && UserDefaults.standard.bool(forKey: "Floatoon.weather")
    @Published private(set) var asking = false
    @Published private(set) var appearance: GameAppearance = .system
    private var needsLocation: Bool { GameFeatures.localConditions && (enabled || appearance == .local) }
    private lazy var manager = CLLocationManager()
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
        // Before the split, weather also controlled the theme.
        if GameFeatures.localConditions && !UserDefaults.standard.bool(forKey: "Floatoon.splitAppearance") {
            if enabled { UserDefaults.standard.set(GameAppearance.local.rawValue, forKey: GameAppearance.key) }
            UserDefaults.standard.set(true, forKey: "Floatoon.splitAppearance")
        }
        appearance = GameAppearance(rawValue: UserDefaults.standard.string(forKey: GameAppearance.key) ?? "") ?? .system
        guard GameFeatures.localConditions else {
            // Preserve the saved local preference for a future rollout.
            if appearance == .local { appearance = .system }
            return
        }
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.delegate = self
    }

    func setAppearance(_ value: GameAppearance) {
        guard GameAppearance.available.contains(value) else { return }
        appearance = value
        UserDefaults.standard.set(value.rawValue, forKey: GameAppearance.key)
        if GameFeatures.localConditions { updatePreferences() }
    }

    func enableFromIntro() {
        guard GameFeatures.localConditions else { return }
        appearance = .local
        setEnabled(true)
    }

    func setEnabled(_ value: Bool) {
        guard GameFeatures.localConditions else { return }
        enabled = value
        updatePreferences()
    }

    private func updatePreferences() {
        UserDefaults.standard.set(enabled, forKey: "Floatoon.weather")
        UserDefaults.standard.set(appearance.rawValue, forKey: GameAppearance.key)
        if !enabled { conditions = SkyConditions() }
        if appearance != .local { scheme = nil }
        guard needsLocation else {
            stop()
            status = ""
            return
        }
        if manager.authorizationStatus == .notDetermined {
            if !asking {
                asking = true
                manager.requestWhenInUseAuthorization()
            }
        } else if permitted {
            beginIfNeeded()
        } else {
            locationUnavailable()
        }
    }

    private func locationUnavailable() {
        if appearance == .local { appearance = .system }
        setEnabled(false)
        status = "Allow location in iPhone or iPad Settings to use Local Conditions."
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .notDetermined {
            if needsLocation && !asking { locationUnavailable() }
            return
        }
        if needsLocation {
            if permitted { beginIfNeeded() }
            else { locationUnavailable() }
        }
        asking = false
    }

    private func stop() {
        manager.stopUpdatingLocation()
        request?.cancel()
        request = nil
        locating = false
    }

    // Inactive interruptions (including permission sheets) are still the same session.
    func sceneChanged(_ phase: ScenePhase) {
        guard GameFeatures.localConditions else { return }
        switch phase {
        case .background:
            active = false
            stop()
            requested = false
        case .active:
            active = true
            if needsLocation && !permitted && !asking { locationUnavailable() }
            beginIfNeeded()
        default: break
        }
    }

    func applyForecast() {
        guard active, needsLocation, permitted, let forecast else { return }
        let now = Date().timeIntervalSince1970
        let theme: ColorScheme? = appearance == .local ? (forecast.daylight(now) ? .light : .dark) : nil
        let weather = enabled ? forecast.conditions(now) : SkyConditions()
        if scheme != theme { scheme = theme }
        if conditions != weather { conditions = weather }
    }

    private func beginIfNeeded() {
        guard active, needsLocation, permitted else { return }
        applyForecast()
        guard !requested, !locating else { return }
        locating = true
        status = "Checking local conditions…"
        manager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard locating else { return }
        locating = false
        status = "Location unavailable. Try again when you reopen the game."
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard active, needsLocation, permitted, locating, !requested else { return }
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
