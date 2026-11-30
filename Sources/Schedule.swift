import Foundation

enum Scene: String, CaseIterable {
    case morning = "MORNING"
    case day = "DAY"
    case sunset = "SUNSET"
    case evening = "EVENING"
    case night = "NIGHT"

    var title: String {
        switch self {
        case .morning: tr("Morning")
        case .day: tr("Day")
        case .sunset: tr("Sunset")
        case .evening: tr("Evening")
        case .night: tr("Night")
        }
    }

    var symbol: String {
        switch self {
        case .morning: "sunrise"
        case .day: "sun.max"
        case .sunset: "sunset"
        case .evening: "moon.haze"
        case .night: "moon.stars"
        }
    }

}

struct SolarCoordinates: Equatable {
    let latitude: Double
    let longitude: Double

    init?(latitude: Double, longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }
}

struct WallpaperChange {
    let time: Date
    let scene: Scene
}

struct SolarSchedule {
    typealias Change = WallpaperChange
    private enum CrossingKind: Equatable {
        case sunrise, sunset, dusk

        var elevation: Double { self == .dusk ? -6 : -0.833 }
    }

    private struct Crossing {
        let time: Date
        let kind: CrossingKind
    }

    let day: DateInterval
    let timeZone: TimeZone
    let coordinates: SolarCoordinates
    let sunrise: Date?
    let sunset: Date?
    let dusk: Date?

    private let changes: [Change]
    private let scenes: Set<Scene>

    init(containing date: Date, calendar: Calendar = .autoupdatingCurrent, coordinates: SolarCoordinates,
         scenes: Set<Scene> = [.day, .sunset, .evening, .night]) {
        let day = calendar.dateInterval(of: .day, for: date)!
        self.day = day
        self.scenes = scenes
        timeZone = calendar.timeZone
        self.coordinates = coordinates
        let start = day.start.addingTimeInterval(-48 * 3600)
        let end = day.end.addingTimeInterval(48 * 3600)
        let crossings = Self.crossings(from: start, to: end, at: coordinates)
        sunrise = crossings.first { $0.kind == .sunrise && day.start <= $0.time && $0.time < day.end }?.time
        sunset = crossings.first { $0.kind == .sunset && day.start <= $0.time && $0.time < day.end }?.time
        dusk = crossings.first { $0.kind == .dusk && day.start <= $0.time && $0.time < day.end }?.time

        var changes: [Change] = []
        var lastSunrise: Date?
        for (index, crossing) in crossings.enumerated() {
            switch crossing.kind {
            case .sunrise:
                lastSunrise = crossing.time
                let hasMorning = scenes.contains(.morning)
                if hasMorning { changes.append(Change(time: crossing.time, scene: .morning)) }
                if scenes.contains(.day) {
                    let nextSet = crossings.dropFirst(index + 1).first { $0.kind == .sunset }
                    let morningDuration = nextSet.map { min(3600, $0.time.timeIntervalSince(crossing.time) / 3) } ?? 3600
                    let dayStart = hasMorning ? crossing.time.addingTimeInterval(morningDuration) : crossing.time
                    changes.append(Change(time: dayStart, scene: .day))
                }
            case .sunset:
                if scenes.contains(.sunset) {
                    // Keep a daytime stage when the sun rises for less than an hour.
                    let lead = lastSunrise.map { min(1800, crossing.time.timeIntervalSince($0) / 2) } ?? 1800
                    changes.append(Change(time: crossing.time.addingTimeInterval(-lead), scene: .sunset))
                }
                if scenes.contains(.evening) { changes.append(Change(time: crossing.time, scene: .evening)) }
            case .dusk:
                if scenes.contains(.night) { changes.append(Change(time: crossing.time, scene: .night)) }
            }
        }
        self.changes = changes.sorted { $0.time < $1.time }
    }

    func startTime(for scene: Scene) -> Date? {
        changes.first { $0.scene == scene && day.start <= $0.time && $0.time < day.end }?.time
    }

    func state(at date: Date) -> (scene: Scene, next: Change?) {
        // With no recent horizon crossing, continuous daylight or darkness
        // determines the scene. In polar twilight there may only be dusk events.
        let scene = changes.last { $0.time <= date }?.scene ?? fallbackScene(at: date)
        return (scene, changes.first { $0.time > date && $0.scene != scene })
    }

    private func fallbackScene(at date: Date) -> Scene {
        let daylight = Self.elevation(at: date, coordinates: coordinates) >= -0.833
        let preference: [Scene] = daylight ? [.day, .morning, .sunset, .evening, .night]
            : [.night, .evening, .sunset, .day, .morning]
        return preference.first(where: scenes.contains) ?? .day
    }

    private static func crossings(from start: Date, to end: Date, at coordinates: SolarCoordinates) -> [Crossing] {
        var results: [Crossing] = []
        var previous = start
        var previousElevation = elevation(at: previous, coordinates: coordinates)
        while previous < end {
            let current = min(previous.addingTimeInterval(120), end)
            let currentElevation = elevation(at: current, coordinates: coordinates)
            let kind: CrossingKind?
            if previousElevation < -0.833 && currentElevation >= -0.833 {
                kind = .sunrise
            } else if previousElevation >= -0.833 && currentElevation < -0.833 {
                kind = .sunset
            } else {
                kind = nil
            }
            var events: [CrossingKind] = kind.map { [$0] } ?? []
            if previousElevation >= -6 && currentElevation < -6 { events.append(.dusk) }
            for event in events {
                var lower = previous
                var upper = current
                let ascending = event == .sunrise
                while upper.timeIntervalSince(lower) > 1 {
                    let midpoint = lower.addingTimeInterval(upper.timeIntervalSince(lower) / 2)
                    let above = elevation(at: midpoint, coordinates: coordinates) >= event.elevation
                    if above == ascending { upper = midpoint } else { lower = midpoint }
                }
                results.append(Crossing(time: upper, kind: event))
            }
            previous = current
            previousElevation = currentElevation
        }
        return results
    }

    // NOAA General Solar Position Calculations. Use UTC here so civil-time
    // offsets and DST affect labels only, never the astronomical calculation.
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private static func elevation(at date: Date, coordinates: SolarCoordinates) -> Double {
        let day = utc.startOfDay(for: date)
        let hours = date.timeIntervalSince(day) / 3600
        let ordinal = Double(utc.ordinality(of: .day, in: .year, for: date)!)
        let yearDays = Double(utc.range(of: .day, in: .year, for: date)!.count)
        let gamma = 2 * Double.pi / yearDays * (ordinal - 1 + (hours - 12) / 24)
        let equation = 229.18 * (0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma)
            - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma))
        let declination = 0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma)
            - 0.006758 * cos(2 * gamma) + 0.000907 * sin(2 * gamma)
            - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)
        let radians = Double.pi / 180
        let latitude = coordinates.latitude * radians
        let hourAngle = ((hours * 60 + equation + 4 * coordinates.longitude) / 4 - 180) * radians
        let sine = sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hourAngle)
        return asin(max(-1, min(1, sine))) / radians
    }
}
