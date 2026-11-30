import Foundation

enum TimeZoneLocation {
    private static let table = try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)

    static func coordinates(for zone: TimeZone) -> SolarCoordinates? {
        guard let table else { return nil }
        return coordinates(for: zone.identifier, in: table)
    }

    static func coordinates(for identifier: String, in table: String) -> SolarCoordinates? {
        for line in table.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard columns.count >= 3, columns[2] == identifier else { continue }
            let position = columns[1]
            guard let breakIndex = position.dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }),
                  let latitude = angle(position[..<breakIndex], degreeDigits: 2),
                  let longitude = angle(position[breakIndex...], degreeDigits: 3) else { return nil }
            return SolarCoordinates(latitude: latitude, longitude: longitude)
        }
        return nil
    }

    private static func angle(_ field: Substring, degreeDigits: Int) -> Double? {
        guard field.first == "+" || field.first == "-" else { return nil }
        let digits = field.dropFirst()
        guard digits.count == degreeDigits + 2 || digits.count == degreeDigits + 4,
              let degrees = Double(digits.prefix(degreeDigits)),
              let minutes = Double(digits.dropFirst(degreeDigits).prefix(2)),
              (0..<60).contains(minutes) else { return nil }
        let seconds = digits.count == degreeDigits + 4 ? Double(digits.suffix(2)) : 0
        guard let seconds, (0..<60).contains(seconds) else { return nil }
        let multiplier = field.first == "-" ? -1.0 : 1.0
        return multiplier * (degrees + minutes / 60 + seconds / 3600)
    }
}
