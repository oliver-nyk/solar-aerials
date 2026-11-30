import Foundation

enum ScheduleMode: String, CaseIterable {
    case solar, custom

    var title: String {
        switch self {
        case .solar: tr("Sunrise and Sunset")
        case .custom: tr("Custom Times")
        }
    }
}

struct CustomSchedule {
    let minutes: [Scene: Int]

    init?(minutes: [Scene: Int]) {
        guard !minutes.isEmpty, minutes.values.allSatisfy({ (0..<1440).contains($0) }),
              Set(minutes.values).count == minutes.count else { return nil }
        self.minutes = minutes
    }

    static func defaults(for scenes: [Scene]) -> [Scene: Int] {
        let hours: [Scene: Int] = [.morning: 6, .day: scenes.contains(.morning) ? 8 : 7,
                                   .sunset: 17, .evening: 19, .night: 21]
        return hours.filter { scenes.contains($0.key) }.mapValues { $0 * 60 }
    }

    func state(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> (scene: Scene, next: WallpaperChange?)? {
        let today = calendar.startOfDay(for: date)
        var events: [Date: Scene] = [:]
        for offset in -1...1 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            // If a clock change merges two starts, the later wall-clock time wins.
            for (scene, minute) in minutes.sorted(by: { $0.value < $1.value }) {
                let components = DateComponents(hour: minute / 60, minute: minute % 60, second: 0)
                if let time = calendar.nextDate(after: day.addingTimeInterval(-1), matching: components,
                                               matchingPolicy: .nextTime, repeatedTimePolicy: .first),
                   calendar.isDate(time, inSameDayAs: day) {
                    events[time] = scene
                }
            }
        }
        let ordered = events.keys.sorted()
        guard let current = ordered.last(where: { $0 <= date }).flatMap({ events[$0] }) else { return nil }
        let next = ordered.first { $0 > date && events[$0] != current }
            .flatMap { time in events[time].map { WallpaperChange(time: time, scene: $0) } }
        return (current, next)
    }

    static func label(for minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}
