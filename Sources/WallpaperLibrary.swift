import Foundation

struct AerialClip: Decodable, Equatable {
    let id: String
    let shotID: String?
    let localizedNameKey: String?
    let subcategories: [String]?
}

struct AerialLocation: Identifiable, Equatable {
    let id: String
    let title: String
    let clips: [Scene: AerialClip]

    var scenes: [Scene] { Scene.allCases.filter { clips[$0] != nil } }
}

struct WallpaperLibrary {
    private struct Manifest: Decodable {
        struct Category: Decodable {
            struct Subcategory: Decodable { let id: String }
            let localizedNameKey: String
            let subcategories: [Subcategory]?
        }
        let assets: [AerialClip]
        let categories: [Category]
    }

    static let defaultLocationID = "golden-gate"

    // Explicit editorial pairings of time-of-day clips from Apple's Landscape
    // catalog. A region alone does not imply that its shots are time variants.
    private static let landscapeSets: [(id: String, title: String, shots: [Scene: String])] = [
        ("golden-gate", tr("Golden Gate Bridge"), [.day: "GG_A_DAY", .sunset: "GG_A_SUNSET", .evening: "GG_A_EVENING", .night: "GG_A_NIGHT"]),
        ("tahoe", tr("Lake Tahoe"), [.morning: "TA_L_001", .day: "TA_L_002", .evening: "TA_D_001", .night: "TA_D_002"]),
        ("sequoia", tr("Sequoia National Park"), [.morning: "A007_C0001", .day: "A010_C0005", .night: "A018_C0002"]),
        ("sonoma", tr("Sonoma"), [.day: "S009_C018_F01", .evening: "S013_C001_F01"]),
        ("oregon", tr("Oregon Coast"), [.day: "R004_C012_F01", .sunset: "R006_C013_S05"]),
        ("monument-valley", tr("Monument Valley"), [.day: "M007_C007_F01", .evening: "M012_C065_S04"]),
        ("grand-canyon", tr("Grand Canyon"), [.day: "G010_C026_0107KE", .sunset: "G009_C003_010678", .evening: "G007_C004"]),
        ("hawaii", tr("Hawaiian Cloudscape"), [.day: "H004_C009", .evening: "H004_C007"]),
        ("great-wall", tr("Great Wall of China"), [.day: "C001_C005", .sunset: "C003_C003"]),
        ("greenland", tr("Greenland"), [.day: "GL_G002_C002", .evening: "GL_G010_C006"])
    ]

    private let defaultSunset = URL(fileURLWithPath: "/System/Library/Wallpapers/.default/Golden Gate.mov")
    private let resources = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions/WallpaperAerialsExtension.appex/Contents/Resources", isDirectory: true)
    private let videoDirectory: URL
    private let clipNames: [String: String]
    let locations: [AerialLocation]
    let assetIDs: Set<String>

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        videoDirectory = support.appendingPathComponent("com.apple.wallpaper/aerials/videos", isDirectory: true)
        let namesPath = resources.appendingPathComponent("TVIdleScreenStrings.bundle/Contents/Resources/Localizable.nocache.loctable")
        let names = (try? Data(contentsOf: namesPath)).flatMap {
            try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
        }
        let language = Bundle.main.preferredLocalizations.first
        let namesKey = ["zh-Hans": "zh_CN", "zh-Hant": "zh_TW"][language ?? ""] ?? "en"
        let englishNames = names?["en"] as? [String: String] ?? [:]
        clipNames = englishNames.merging(names?[namesKey] as? [String: String] ?? [:]) { _, localized in localized }

        let manifestURL = resources.appendingPathComponent("entries.json")
        let manifest = (try? Data(contentsOf: manifestURL)).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        let landscapeIDs = Set(manifest?.categories.first { $0.localizedNameKey == "AerialCategoryLandscapes" }?
            .subcategories?.map(\.id) ?? [])
        let entries = (manifest?.assets ?? []).reduce(into: [String: AerialClip]()) { entries, entry in
            if let key = entry.shotID, UUID(uuidString: entry.id) != nil,
               entry.subcategories?.contains(where: landscapeIDs.contains) == true, entries[key] == nil {
                entries[key] = entry
            }
        }
        locations = Self.landscapeSets.compactMap { group in
            let clips = group.shots.compactMapValues { entries[$0] }
            guard clips.count >= 2 else { return nil }
            return AerialLocation(id: group.id, title: group.title, clips: clips)
        }
        assetIDs = Set(locations.flatMap { $0.clips.values.map { $0.id.uppercased() } })
    }

    func thumbnail(for clip: AerialClip) -> URL {
        resources.appendingPathComponent(clip.id + ".png")
    }

    func name(for clip: AerialClip) -> String {
        clip.localizedNameKey.flatMap { clipNames[$0] } ?? clip.shotID ?? clip.id
    }

    func localVideo(for clip: AerialClip) -> URL? {
        if clip.shotID == "GG_A_SUNSET", Self.isVideo(defaultSunset) { return defaultSunset }
        let video = videoDirectory.appendingPathComponent(clip.id + ".mov")
        return Self.isVideo(video) ? video : nil
    }

    private static func isVideo(_ url: URL) -> Bool {
        guard let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize), bytes > 1_000_000,
              let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        guard let header = try? file.read(upToCount: 12), header.count == 12 else { return false }
        let atom = String(decoding: header[4..<8], as: UTF8.self)
        return ["ftyp", "moov", "mdat", "wide", "free"].contains(atom)
    }
}
