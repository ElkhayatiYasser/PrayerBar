// PrayerBar: a small prayer times app for the Mac menu bar (macOS 13 or newer).
// Times are calculated on this Mac. No account or internet connection is needed.
import SwiftUI
import AppKit
import UserNotifications
import ServiceManagement

// MARK: - Prayer times

enum Prayer: String, CaseIterable, Identifiable {
    case fajr = "Fajr", sunrise = "Sunrise", dhuhr = "Dhuhr"
    case asr = "Asr", maghrib = "Maghrib", isha = "Isha"
    var id: String { rawValue }
    static let daily: [Prayer] = [.fajr, .dhuhr, .asr, .maghrib, .isha]
}

struct PrayerTime: Identifiable {
    let prayer: Prayer
    let date: Date
    var id: Date { date }
}

struct Method: Identifiable {
    let name: String
    let fajrAngle: Double
    let ishaAngle: Double
    let ishaMinutes: Double?   // when set, Isha is this long after Maghrib
    var offsets: [Prayer: Double] = [:]   // fixed minutes the authority adds
    var id: String { name }

    static let diyanet = "Diyanet (Netherlands)"
    static let habous = "Habous (Morocco)"
    static let all: [Method] = [
        Method(name: diyanet, fajrAngle: 18, ishaAngle: 16, ishaMinutes: nil),
        Method(name: habous, fajrAngle: 19, ishaAngle: 17, ishaMinutes: nil,
               offsets: [.sunrise: -3, .dhuhr: 5, .maghrib: 5]),
        Method(name: "Muslim World League", fajrAngle: 18, ishaAngle: 17, ishaMinutes: nil),
        Method(name: "Egyptian Authority", fajrAngle: 19.5, ishaAngle: 17.5, ishaMinutes: nil),
        Method(name: "ISNA (15 degrees)", fajrAngle: 15, ishaAngle: 15, ishaMinutes: nil),
        Method(name: "France (12 degrees)", fajrAngle: 12, ishaAngle: 12, ishaMinutes: nil),
        Method(name: "Umm al-Qura", fajrAngle: 18.5, ishaAngle: 0, ishaMinutes: 90)
    ]
}

/// To use another source later (for example Mawaqit, with their permission),
/// write a new type that conforms to this protocol and use it in Model.source.
protocol TimesSource {
    func times(for day: Date, prefs: Prefs) -> [PrayerTime]
}

struct CalculatedTimes: TimesSource {
    private func rad(_ d: Double) -> Double { d * .pi / 180 }
    private func deg(_ r: Double) -> Double { r * 180 / .pi }
    private func wrap(_ x: Double, _ m: Double) -> Double { x - m * floor(x / m) }

    /// Sun declination in degrees and equation of time in hours.
    private func sun(_ jd: Double) -> (decl: Double, eqt: Double) {
        let d = jd - 2451545.0
        let g = wrap(357.529 + 0.98560028 * d, 360)
        let q = wrap(280.459 + 0.98564736 * d, 360)
        let l = wrap(q + 1.915 * sin(rad(g)) + 0.020 * sin(rad(2 * g)), 360)
        let e = 23.439 - 0.00000036 * d
        let ra = wrap(deg(atan2(cos(rad(e)) * sin(rad(l)), cos(rad(l)))) / 15, 24)
        var eqt = q / 15 - ra
        if eqt > 12 { eqt -= 24 }
        if eqt < -12 { eqt += 24 }
        return (deg(asin(sin(rad(e)) * sin(rad(l)))), eqt)
    }

    // Diyanet's summer limits, measured from its published 2026 tables:
    // minutes from Fajr to sunrise and from sunset to Isha, on the days in `knots`
    // (day of the year), for Eindhoven and Diemen. Other places are interpolated.
    private static let knots: [Double] = [111, 121, 131, 141, 152, 162, 172, 182, 192, 202, 213, 223, 233, 238]
    private static let fajrSouth: [Double] = [133.5, 119.7, 108.2, 99.7, 94.2, 91.6, 90.1, 91.5, 94.2, 98.1, 107.7, 117.1, 127.9, 134.1]
    private static let fajrNorth: [Double] = [135.4, 121.9, 109.7, 102.6, 96.5, 93.6, 91.9, 93.5, 96.5, 101.0, 109.2, 119.2, 128.7, 134.9]
    private static let ishaSouth: [Double] = [115.7, 108.1, 98.1, 90.2, 84.3, 82.2, 81.4, 81.6, 83.9, 88.0, 96.7, 107.2, 117.1, 122.0]
    private static let ishaNorth: [Double] = [119.4, 109.3, 99.6, 91.1, 86.6, 84.1, 83.2, 83.5, 86.2, 90.8, 98.1, 108.3, 120.8, 127.0]

    private func summerGap(_ south: [Double], _ north: [Double], dayOfYear: Double, lat: Double) -> Double? {
        let k = CalculatedTimes.knots
        guard dayOfYear >= k[0], dayOfYear <= k[k.count - 1] else { return nil }
        var j = 0
        while j < k.count - 2 && k[j + 1] <= dayOfYear { j += 1 }
        let u = (dayOfYear - k[j]) / (k[j + 1] - k[j])
        let a = south[j] * (1 - u) + south[j + 1] * u
        let b = north[j] * (1 - u) + north[j + 1] * u
        let w = (lat - 51.4416) / (52.339 - 51.4416)
        return a * (1 - w) + b * w
    }

    /// Minutes after midnight UTC for Fajr, sunrise, Dhuhr, Asr, Maghrib and Isha.
    private func diyanetMinutes(midnight: Date, month: Int, day: Int, lat: Double, lon: Double) -> [Double] {
        let s = sun(midnight.timeIntervalSince1970 / 86400 + 2440587.5)
        let noon = (12 - s.eqt - lon / 15) * 60
        func arc(_ angle: Double) -> Double {
            let top = -sin(rad(angle)) - sin(rad(s.decl)) * sin(rad(lat))
            let bottom = cos(rad(s.decl)) * cos(rad(lat))
            return deg(acos(top / bottom)) * 4
        }
        let half = arc(0.833)
        let sunrise = noon - half
        let sunset = noon + half
        let asrArc = arc(-deg(atan(1 / (1 + tan(rad(abs(lat - s.decl)))))))
        var fajr = noon - arc(18)
        var isha = noon + arc(16)

        let before: [Int] = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
        let dayOfYear = Double(before[month - 1] + day)
        // Rotterdam and The Hague run slightly wider than the two reference cities.
        let nearRotterdam = lat > 51.7 && lat < 52.25
        if let gap = summerGap(CalculatedTimes.fajrSouth, CalculatedTimes.fajrNorth, dayOfYear: dayOfYear, lat: lat) {
            let limit = sunrise - gap - (nearRotterdam ? 2.5 : 0)
            if fajr.isNaN || limit > fajr { fajr = limit }
        }
        if let gap = summerGap(CalculatedTimes.ishaSouth, CalculatedTimes.ishaNorth, dayOfYear: dayOfYear, lat: lat) {
            let limit = sunset + gap + (nearRotterdam ? 1.7 : 0)
            if isha.isNaN || limit < isha { isha = limit }
        }
        return [fajr, sunrise - 7, noon + 5, noon + asrArc + 4, sunset + 7, isha]
    }

    func times(for day: Date, prefs: Prefs) -> [PrayerTime] {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = prefs.timeZone
        let c = local.dateComponents([.year, .month, .day], from: day)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let midnight = utc.date(from: c) else { return [] }

        let lat = min(max(prefs.latitude, -60), 60)
        let lon = min(max(prefs.longitude, -180), 180)
        let method = prefs.method
        if method.name == Method.diyanet {
            let minutes = diyanetMinutes(midnight: midnight, month: c.month ?? 1, day: c.day ?? 1, lat: lat, lon: lon)
            return zip(Prayer.allCases, minutes).map { prayer, value in
                let adjust = Double(prefs.adjust[prayer.rawValue] ?? 0)
                return PrayerTime(prayer: prayer, date: midnight.addingTimeInterval((value.rounded() + adjust) * 60))
            }
        }
        let base = midnight.timeIntervalSince1970 / 86400 + 2440587.5 - lon / 360

        func noon(_ t: Double) -> Double { 12 - sun(base + t / 24).eqt }
        /// Hour at which the sun is `angle` degrees below the horizon. NaN if it never is.
        func at(_ angle: Double, _ t: Double, before: Bool) -> Double {
            let decl = sun(base + t / 24).decl
            let x = (-sin(rad(angle)) - sin(rad(decl)) * sin(rad(lat))) / (cos(rad(decl)) * cos(rad(lat)))
            let h = deg(acos(x)) / 15
            return noon(t) + (before ? -h : h)
        }

        let sunrise = at(0.833, 6, before: true)
        let sunset = at(0.833, 18, before: false)
        let dhuhr = noon(12)
        let shadow = (prefs.hanafiAsr ? 2.0 : 1.0) + tan(rad(abs(lat - sun(base + 0.625).decl)))
        let asr = at(-deg(atan(1 / shadow)), 15, before: false)

        // In a northern summer the sky never gets fully dark, so limit
        // Fajr and Isha to a share of the night (the angle-based rule).
        let night = 24 - (sunset - sunrise)
        var fajr = at(method.fajrAngle, 5, before: true)
        let fajrLimit = method.fajrAngle / 60 * night
        if fajr.isNaN || sunrise - fajr > fajrLimit { fajr = sunrise - fajrLimit }
        var isha: Double
        if let minutes = method.ishaMinutes {
            isha = sunset + minutes / 60
        } else {
            isha = at(method.ishaAngle, 18, before: false)
            let ishaLimit = method.ishaAngle / 60 * night
            if isha.isNaN || isha - sunset > ishaLimit { isha = sunset + ishaLimit }
        }

        let hours: [(Prayer, Double)] = [
            (.fajr, fajr), (.sunrise, sunrise), (.dhuhr, dhuhr),
            (.asr, asr), (.maghrib, sunset), (.isha, isha)
        ]
        return hours.map { item in
            let offset = method.offsets[item.0] ?? 0
            let minutes = ((item.1 - lon / 15) * 60 + offset).rounded()
            let adjust = Double(prefs.adjust[item.0.rawValue] ?? 0)
            return PrayerTime(prayer: item.0, date: midnight.addingTimeInterval((minutes + adjust) * 60))
        }
    }
}

// MARK: - Settings

struct Country: Identifiable {
    let name: String
    let timeZone: TimeZone
    let methodName: String
    let cities: [City]
    var id: String { name }

    static let all: [Country] = [
        Country(name: "Netherlands", timeZone: TimeZone(identifier: "Europe/Amsterdam") ?? .current,
                methodName: Method.diyanet, cities: [
            City(name: "Rotterdam", lat: 51.9244, lon: 4.4777),
            City(name: "Schiedam", lat: 51.9217, lon: 4.3988),
            City(name: "Amsterdam", lat: 52.3676, lon: 4.9041),
            City(name: "Zaandam", lat: 52.4389, lon: 4.8264),
            City(name: "The Hague", lat: 52.0705, lon: 4.3007),
            City(name: "Utrecht", lat: 52.0907, lon: 5.1214),
            City(name: "Eindhoven", lat: 51.4416, lon: 5.4697)
        ]),
        // Morocco has been on GMT all year since 20 September 2026. A fixed zone
        // is used because an older macOS may still have the previous rule.
        Country(name: "Morocco", timeZone: TimeZone(secondsFromGMT: 0) ?? .current,
                methodName: Method.habous, cities: [
            City(name: "Agadir", lat: 30.4278, lon: -9.5981),
            City(name: "Al Hoceima", lat: 35.2517, lon: -3.9372),
            City(name: "Casablanca", lat: 33.5883, lon: -7.6114),
            City(name: "Fez", lat: 34.0331, lon: -5.0003),
            City(name: "Marrakech", lat: 31.6295, lon: -7.9811),
            City(name: "Meknes", lat: 33.8935, lon: -5.5473),
            City(name: "Nador", lat: 35.1681, lon: -2.9335),
            City(name: "Oujda", lat: 34.6814, lon: -1.9086),
            City(name: "Rabat", lat: 34.0209, lon: -6.8416),
            City(name: "Tangier", lat: 35.7595, lon: -5.8340),
            City(name: "Tetouan", lat: 35.5785, lon: -5.3684)
        ])
    ]

    static func containing(_ city: String) -> Country? {
        all.first { country in country.cities.contains { $0.name == city } }
    }
}

struct City: Identifiable {
    let name: String
    let lat: Double
    let lon: Double
    var id: String { name }
}

struct Prefs: Codable, Equatable {
    var city = "Rotterdam"
    var latitude = 51.9244
    var longitude = 4.4777
    var methodName = Method.diyanet
    var hanafiAsr = false
    var notify = true
    var adjust: [String: Int] = [:]   // minutes added to each calculated time
    var iqama: [String: Int] = [:]    // minutes from adhan to iqama, 0 hides it
    // Optional, so that settings saved by an older version still load.
    var savedAdjust: [String: [String: Int]]?
    var savedIqama: [String: [String: Int]]?
    var colorCard: Bool?       // nil means on
    var earlyMinutes: Int?     // nil means no early reminder
    var dhikrMinutes: Int?     // nil means every 15 minutes, 0 means off

    var dhikrEvery: Int {
        get { dhikrMinutes ?? 15 }
        set { dhikrMinutes = newValue }
    }

    var showsCard: Bool {
        get { colorCard ?? true }
        set { colorCard = newValue }
    }
    var early: Int {
        get { earlyMinutes ?? 0 }
        set { earlyMinutes = newValue }
    }

    /// A listed city uses its own local time. "Custom" uses this Mac's time zone.
    var timeZone: TimeZone { Country.containing(city)?.timeZone ?? .current }

    /// Changes city. In another country it also switches to that country's method,
    /// and keeps the minutes you set for each country apart.
    mutating func select(city name: String) {
        let old = Country.containing(city)?.name ?? "Custom"
        let country = Country.containing(name)
        let new = country?.name ?? "Custom"
        city = name
        if let place = country?.cities.first(where: { $0.name == name }) {
            latitude = place.lat
            longitude = place.lon
        }
        guard new != old else { return }
        var adjusts = savedAdjust ?? [:]
        var iqamas = savedIqama ?? [:]
        adjusts[old] = adjust
        iqamas[old] = iqama
        adjust = adjusts[new] ?? [:]
        iqama = iqamas[new] ?? [:]
        savedAdjust = adjusts
        savedIqama = iqamas
        if let country = country { methodName = country.methodName }
    }

    func clock(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    var method: Method { Method.all.first { $0.name == methodName } ?? Method.all[0] }

    static func load() -> Prefs {
        guard let data = UserDefaults.standard.data(forKey: "prefs"),
              let saved = try? JSONDecoder().decode(Prefs.self, from: data) else { return Prefs() }
        return saved
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "prefs")
        }
    }
}

// MARK: - Model

final class Model: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published var now = Date()
    @Published var showSettings = false
    @Published var startsAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginNote = ""
    @Published var prefs = Prefs.load() {
        didSet {
            guard prefs != oldValue else { return }
            prefs.save()
            if prefs.dhikrEvery != oldValue.dhikrEvery { lastDhikr = Date() }
            scheduleSoon()
        }
    }
    let source: TimesSource = CalculatedTimes()
    private var timer: Timer?
    private var pending: DispatchWorkItem?
    private var scheduledDay: Date?
    private var lastCheck = Date()
    private var lastDhikr = Date()
    private var dhikrIndex = 0
    private var activity: NSObjectProtocol?

    override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.schedule() }
        }
        // Keeps macOS from slowing the timer down, so cards appear on time.
        // The Mac can still go to sleep as usual.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Prayer time reminders")
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        now = Date()
        if scheduledDay != Calendar.current.startOfDay(for: now) { schedule() }
        checkCards()
        if prefs.dhikrEvery > 0 && now.timeIntervalSince(lastDhikr) >= Double(prefs.dhikrEvery * 60) {
            showDhikr()
        }
    }

    /// Shows the next dhikr in the list and restarts the wait.
    func showDhikr() {
        lastDhikr = Date()
        let dhikr = Dhikr.all[dhikrIndex % Dhikr.all.count]
        dhikrIndex += 1
        Task { @MainActor in
            // A prayer card is more important, so leave the screen to it.
            guard !CardPresenter.prayer.isShowing else { return }
            CardPresenter.dhikr.show(size: NSSize(width: 230, height: 84), corner: true, seconds: 10) { close in
                AnyView(DhikrView(dhikr: dhikr, close: close))
            }
        }
    }

    /// Shows a card for a prayer (or early reminder) that came due since the last check.
    private func checkCards() {
        let from = lastCheck
        let current = now
        lastCheck = current
        guard prefs.showsCard else { return }
        let lead = TimeInterval(prefs.early * 60)
        for item in day(-1) + day(0) + day(1) where item.prayer != .sunrise {
            let reminder = item.date.addingTimeInterval(-lead)
            if item.date > from && item.date <= current {
                // After sleep, skip prayers that started more than 10 minutes ago.
                if current.timeIntervalSince(item.date) < 600 { showCard(item, early: false) }
            } else if lead > 0 && reminder > from && reminder <= current && item.date > current {
                showCard(item, early: true)
            }
        }
    }

    private func showCard(_ item: PrayerTime, early: Bool) {
        let name = item.prayer.rawValue
        let minutes = Int((item.date.timeIntervalSince(now) / 60).rounded(.up))
        var detail = prefs.clock(item.date)
        if prefs.city != "Custom" { detail += " in \(prefs.city)" }
        let wait = prefs.iqama[name] ?? 0
        if wait > 0 { detail += ", iqama \(prefs.clock(item.date.addingTimeInterval(Double(wait) * 60)))" }
        let title = early ? "\(name) in \(minutes) min" : "Time for \(name)"
        present(CardContent(prayer: item.prayer, title: title, detail: detail), seconds: early ? 60 : 300)
    }

    func showTestCard() {
        guard let next = next else { return }
        let content = CardContent(prayer: next.prayer, title: "Time for \(next.prayer.rawValue)",
                                  detail: "This is a test")
        present(content, seconds: 20)
    }

    private func present(_ content: CardContent, seconds: Double) {
        Task { @MainActor in
            CardPresenter.dhikr.close()
            CardPresenter.prayer.show(size: NSSize(width: 500, height: 120), corner: false, seconds: seconds) { close in
                AnyView(CardView(content: content, close: close))
            }
        }
    }

    /// Reads the switch again, because it can also be changed in System Settings.
    func refreshLogin() {
        startsAtLogin = SMAppService.mainApp.status == .enabled
        if startsAtLogin { loginNote = "" }
    }

    func setStartAtLogin(_ on: Bool) {
        loginNote = ""
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginNote = "That didn't work: \(error.localizedDescription)"
        }
        refreshLogin()
        if on && SMAppService.mainApp.status == .requiresApproval {
            loginNote = "Turn on PrayerBar in System Settings > General > Login Items."
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    func day(_ offset: Int) -> [PrayerTime] {
        let d = Calendar.current.date(byAdding: .day, value: offset, to: now) ?? now
        return source.times(for: d, prefs: prefs)
    }

    var next: PrayerTime? {
        // Yesterday is included because Isha can fall after midnight in summer.
        (day(-1) + day(0) + day(1)).first { $0.prayer != .sunrise && $0.date > now }
    }

    var countdown: String {
        guard let next = next else { return "" }
        let minutes = Int((next.date.timeIntervalSince(now) / 60).rounded(.up))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    var menuTitle: String {
        guard let next = next else { return "Prayer" }
        return "\(next.prayer.rawValue) \(countdown)"
    }

    private func scheduleSoon() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.schedule() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// Plans notifications for the next 7 days.
    private func schedule() {
        scheduledDay = Calendar.current.startOfDay(for: Date())
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard prefs.notify else { return }
        for offset in -1..<7 {
            for item in day(offset) where item.prayer != .sunrise && item.date > Date() {
                let content = UNMutableNotificationContent()
                content.title = "\(item.prayer.rawValue) time"
                content.body = prefs.city == "Custom" ? "It is \(prefs.clock(item.date))." : "It is \(prefs.clock(item.date)) in \(prefs.city)."
                content.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                center.add(UNNotificationRequest(identifier: "\(offset)-\(item.prayer.rawValue)",
                                                 content: content, trigger: trigger))
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

// MARK: - Color card

struct CardContent {
    let prayer: Prayer
    let title: String
    let detail: String

    var symbol: String {
        switch prayer {
        case .fajr, .sunrise: return "sunrise.fill"
        case .dhuhr: return "sun.max.fill"
        case .asr: return "sun.min.fill"
        case .maghrib: return "sunset.fill"
        case .isha: return "moon.stars.fill"
        }
    }

    var colors: [Color] {
        switch prayer {
        case .fajr, .sunrise:
            return [Color(red: 0.20, green: 0.16, blue: 0.55), Color(red: 0.75, green: 0.25, blue: 0.55)]
        case .dhuhr:
            return [Color(red: 0.05, green: 0.35, blue: 0.80), Color(red: 0.00, green: 0.48, blue: 0.55)]
        case .asr:
            return [Color(red: 0.78, green: 0.32, blue: 0.02), Color(red: 0.72, green: 0.12, blue: 0.25)]
        case .maghrib:
            return [Color(red: 0.78, green: 0.12, blue: 0.28), Color(red: 0.42, green: 0.10, blue: 0.55)]
        case .isha:
            return [Color(red: 0.08, green: 0.12, blue: 0.40), Color(red: 0.36, green: 0.16, blue: 0.65)]
        }
    }
}

struct CardView: View {
    let content: CardContent
    let close: () -> Void

    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: content.symbol).font(.system(size: 44))
            VStack(alignment: .leading, spacing: 4) {
                Text(content.title).font(.system(size: 28, weight: .bold))
                Text(content.detail).font(.system(size: 16, weight: .medium))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            Button(action: close) {
                Text("Close")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.3)))
            }
            .buttonStyle(.plain)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 24)
        .frame(width: 500, height: 120)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(LinearGradient(colors: content.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.white.opacity(0.7), lineWidth: 3))
    }
}

struct Dhikr {
    let arabic: String
    let latin: String
    let colors: [Color]

    static let all: [Dhikr] = [
        Dhikr(arabic: "الله أكبر", latin: "Allahu Akbar",
              colors: [Color(red: 0.00, green: 0.42, blue: 0.32), Color(red: 0.00, green: 0.48, blue: 0.52)]),
        Dhikr(arabic: "سبحان الله", latin: "Subhanallah",
              colors: [Color(red: 0.10, green: 0.32, blue: 0.75), Color(red: 0.30, green: 0.22, blue: 0.72)]),
        Dhikr(arabic: "الحمد لله", latin: "Alhamdulillah",
              colors: [Color(red: 0.74, green: 0.34, blue: 0.02), Color(red: 0.70, green: 0.18, blue: 0.20)]),
        Dhikr(arabic: "لا إله إلا الله", latin: "La ilaha illallah",
              colors: [Color(red: 0.48, green: 0.16, blue: 0.62), Color(red: 0.70, green: 0.16, blue: 0.46)])
    ]
}

/// The small card. Click anywhere on it to close it.
struct DhikrView: View {
    let dhikr: Dhikr
    let close: () -> Void

    var body: some View {
        Button(action: close) {
            VStack(spacing: 4) {
                Text(dhikr.arabic).font(.system(size: 28, weight: .bold))
                Text(dhikr.latin).font(.system(size: 14, weight: .medium))
            }
            .foregroundColor(.white)
            .frame(width: 230, height: 84)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(LinearGradient(colors: dhikr.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Lets a card react to the first click, while you are in another app.
final class CardHost: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows a card above other windows, on every desktop. It never takes the keyboard.
@MainActor
final class CardPresenter {
    static let prayer = CardPresenter()
    static let dhikr = CardPresenter()
    private var panel: NSPanel?
    private var closing: Task<Void, Never>?

    var isShowing: Bool { panel != nil }

    /// `corner` puts the card at the top right, otherwise it goes at the top center.
    func show(size: NSSize, corner: Bool, seconds: Double, content: (@escaping () -> Void) -> AnyView) {
        close()
        let card = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        card.isReleasedWhenClosed = false
        card.isOpaque = false
        card.backgroundColor = .clear
        card.hasShadow = true
        card.hidesOnDeactivate = false
        card.level = .statusBar
        card.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        card.contentView = CardHost(rootView: content({ [weak self] in self?.close() }))
        card.setContentSize(size)

        // Use the screen the pointer is on.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            let x = corner ? area.maxX - size.width - 16 : area.midX - size.width / 2
            card.setFrameOrigin(NSPoint(x: x, y: area.maxY - size.height - 16))
        }
        card.orderFrontRegardless()
        panel = card

        closing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled { self?.close() }
        }
    }

    func close() {
        closing?.cancel()
        closing = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

// MARK: - Interface

struct PanelView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let next = model.next {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next prayer").font(.caption).foregroundColor(.secondary)
                    Text("\(next.prayer.rawValue) in \(model.countdown)").font(.title2.bold())
                    Text("\(model.prefs.city), \(model.prefs.methodName)").font(.caption).foregroundColor(.secondary)
                    if model.prefs.timeZone.secondsFromGMT(for: model.now) != TimeZone.current.secondsFromGMT(for: model.now) {
                        Text("Times are in \(model.prefs.city) local time").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            Divider()
            ForEach(model.day(0)) { item in row(item) }
            Divider()
            if model.showSettings {
                SettingsPanel(prefs: $model.prefs, testCard: { model.showTestCard() },
                              testDhikr: { model.showDhikr() },
                              startsAtLogin: Binding(get: { model.startsAtLogin },
                                                     set: { model.setStartAtLogin($0) }),
                              loginNote: model.loginNote)
                Divider()
            }
            HStack {
                Button(model.showSettings ? "Hide settings" : "Settings") {
                    model.refreshLogin()
                    model.showSettings.toggle()
                }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private func row(_ item: PrayerTime) -> some View {
        let isNext = item.date == model.next?.date
        let wait = model.prefs.iqama[item.prayer.rawValue] ?? 0
        return HStack {
            Text(item.prayer.rawValue)
            Spacer()
            if wait > 0 && item.prayer != .sunrise {
                Text("iqama \(clock(item.date.addingTimeInterval(Double(wait) * 60)))")
                    .font(.caption).foregroundColor(.secondary)
            }
            Text(clock(item.date)).monospacedDigit()
        }
        .fontWeight(isNext ? .bold : .regular)
        .foregroundColor(isNext ? .accentColor : (item.prayer == .sunrise ? .secondary : .primary))
    }

    private func clock(_ date: Date) -> String {
        model.prefs.clock(date)
    }
}

struct SettingsPanel: View {
    @Binding var prefs: Prefs
    let testCard: () -> Void
    let testDhikr: () -> Void
    @Binding var startsAtLogin: Bool
    let loginNote: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("City", selection: cityBinding) {
                ForEach(Country.all) { country in
                    Section(country.name) {
                        ForEach(country.cities) { city in Text(city.name).tag(city.name) }
                    }
                }
                Text("Custom").tag("Custom")
            }
            if prefs.city == "Custom" {
                HStack {
                    TextField("Latitude", value: $prefs.latitude, format: .number.precision(.fractionLength(0...4)))
                    TextField("Longitude", value: $prefs.longitude, format: .number.precision(.fractionLength(0...4)))
                }
                .textFieldStyle(.roundedBorder)
            }
            Picker("Method", selection: $prefs.methodName) {
                ForEach(Method.all) { Text($0.name).tag($0.name) }
            }
            if prefs.methodName != Method.diyanet {
                Toggle("Hanafi Asr (later)", isOn: $prefs.hanafiAsr)
            }
            Toggle("Start with my Mac", isOn: $startsAtLogin)
            if !loginNote.isEmpty {
                Text(loginNote).font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Normal notification", isOn: $prefs.notify)
            HStack {
                Toggle("Color card on screen", isOn: $prefs.showsCard)
                Spacer()
                Button("Test") { testCard() }
            }
            if prefs.showsCard {
                Picker("Extra card before", selection: $prefs.early) {
                    Text("Off").tag(0)
                    Text("5 min").tag(5)
                    Text("10 min").tag(10)
                    Text("15 min").tag(15)
                    Text("30 min").tag(30)
                }
            }
            HStack {
                Picker("Adhkar card", selection: $prefs.dhikrEvery) {
                    Text("Off").tag(0)
                    Text("Every 5 min").tag(5)
                    Text("Every 10 min").tag(10)
                    Text("Every 15 min").tag(15)
                    Text("Every 30 min").tag(30)
                }
                Button("Test") { testDhikr() }
            }
            HStack {
                Text("Match your mosque (minutes)").font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Reset") { prefs.adjust = [:] }.font(.caption)
            }
            ForEach(Prayer.daily) { p in
                HStack {
                    Text(p.rawValue).frame(width: 62, alignment: .leading)
                    Stepper("Adjust \(prefs.adjust[p.rawValue] ?? 0)", value: minutes(\.adjust, p), in: -90...90)
                    Spacer()
                    Stepper("Iqama \(prefs.iqama[p.rawValue] ?? 0)", value: minutes(\.iqama, p), in: 0...90)
                }
                .font(.caption)
            }
        }
    }

    private var cityBinding: Binding<String> {
        Binding(get: { prefs.city }, set: { name in
            var p = prefs
            p.select(city: name)
            prefs = p
        })
    }

    private func minutes(_ path: WritableKeyPath<Prefs, [String: Int]>, _ p: Prayer) -> Binding<Int> {
        Binding(get: { prefs[keyPath: path][p.rawValue] ?? 0 },
                set: { prefs[keyPath: path][p.rawValue] = $0 })
    }
}

@main
struct PrayerBarApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
        } label: {
            Text(model.menuTitle)
        }
        .menuBarExtraStyle(.window)
    }
}
