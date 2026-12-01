import Foundation

struct AerialClip: Decodable, Equatable {
    let id: String
    let shotID: String?
    let localizedNameKey: String?
    let accessibilityLabel: String?
    let fourKHighFrameRate: URL?
    let fourKHDRHighFrameRate: URL?
    let fourKSDR: URL?
    let fourKHDR: URL?
    let fullHDSDR: URL?

    private enum CodingKeys: String, CodingKey {
        case id, shotID, localizedNameKey, accessibilityLabel
        case fourKHighFrameRate = "url-4K-SDR-240FPS"
        case fourKHDRHighFrameRate = "url-4K-HDR-240FPS"
        case fourKSDR = "url-4K-SDR"
        case fourKHDR = "url-4K-HDR"
        case fullHDSDR = "url-1080-SDR"
    }

    var downloads: [(directory: String, url: URL?)] {
        [("4KSDR240FPS", fourKHighFrameRate), ("4KHDR240FPS", fourKHDRHighFrameRate),
         ("4KSDR", fourKSDR), ("4KHDR", fourKHDR), ("1080SDR", fullHDSDR)]
    }

    func fillingMissingMetadata(from fallback: AerialClip?) -> AerialClip {
        AerialClip(id: id, shotID: shotID ?? fallback?.shotID,
                   localizedNameKey: localizedNameKey ?? fallback?.localizedNameKey,
                   accessibilityLabel: accessibilityLabel ?? fallback?.accessibilityLabel,
                   fourKHighFrameRate: fourKHighFrameRate ?? fallback?.fourKHighFrameRate,
                   fourKHDRHighFrameRate: fourKHDRHighFrameRate ?? fallback?.fourKHDRHighFrameRate,
                   fourKSDR: fourKSDR ?? fallback?.fourKSDR, fourKHDR: fourKHDR ?? fallback?.fourKHDR,
                   fullHDSDR: fullHDSDR ?? fallback?.fullHDSDR)
    }
}

struct AerialLocation: Identifiable, Equatable {
    let id: String
    let title: String
    let clips: [Scene: AerialClip]

    var scenes: [Scene] { Scene.allCases.filter { clips[$0] != nil } }
}

struct WallpaperLibrary {
    private struct Manifest: Decodable {
        let assets: [AerialClip]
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

    // Older Apple catalogs may omit the production shot identifier.
    private static let shotByAssetID: [String: String] = [
        "4207734D-74FE-4F92-B5E1-6EC8DEE24A15": "GG_A_SUNSET",
        "6511D2B5-E185-4886-9505-B4004E920D27": "GG_A_DAY",
        "3FD9FD5C-6DC5-4362-9932-4087C942F1C5": "GG_A_EVENING",
        "86E89C23-C39B-44C8-A985-E56EEA6456FE": "GG_A_NIGHT",
        "4C108785-A7BA-422E-9C79-B0129F1D5550": "TA_L_002",
        "B2FC91ED-6891-4DEB-85A1-268B2B4160B6": "TA_L_001",
        "52ACB9B8-75FC-4516-BC60-4550CFF3B661": "TA_D_001",
        "CF6347E2-4F81-4410-8892-4830991B6C5A": "TA_D_002",
        "6D6834A4-2F0F-479A-B053-7D4DC5CB8EB7": "A007_C0001",
        "F88CDF4A-9681-4D1F-88FE-34F1A3C6A62B": "A010_C0005",
        "97C3047F-ED39-472C-9778-CABF25D8682D": "A018_C0002",
        "94DAB450-A650-4DFC-99B2-A0F0D8AD6649": "S013_C001_F01",
        "C3C48B18-E4AE-4A62-877D-0B0D74CDC9E0": "S009_C018_F01",
        "8A57476A-E177-4AAD-B317-643F681584E1": "R006_C013_S05",
        "15A8BC97-45AC-45DC-9AF9-313808C578BC": "R004_C012_F01",
        "AB7FC3C3-8853-45CD-AB6E-89F0985C2922": "M012_C065_S04",
        "100858D2-FE01-4B70-8E2D-3FCF20AFE6B5": "M007_C007_F01",
        "8002C4C8-C611-4894-A068-3D3A3C03472A": "G010_C026_0107KE",
        "E334A6D2-7145-47C8-9B00-C20DED08B2D5": "G007_C004",
        "F9F918CD-E15F-4F01-A326-84A44650C5C9": "G009_C003_010678",
        "258A6797-CC13-4C3A-AB35-4F25CA3BF474": "H004_C009",
        "82BD33C9-B6D2-47E7-9C42-AA3B7758921A": "H004_C007",
        "044AD56C-A107-41B2-90CC-E60CCACFBCF5": "C003_C003",
        "F0236EC5-EE72-4058-A6CE-1F7D2E8253BF": "C001_C005",
        "EE01F02D-1413-436C-AB05-410F224A5B7B": "GL_G010_C006",
        "2F52E34C-39D4-4AB1-9025-8F7141FAA720": "GL_G002_C002",
    ]

    private let defaultSunset = URL(fileURLWithPath: "/System/Library/Wallpapers/.default/Golden Gate.mov")
    private let thumbnailDirectories: [URL]
    private let videoDirectories: [URL]
    private let usingModernCache: Bool
    private let builtInSunsetAvailable: Bool
    private let clipNames: [String: String]
    let locations: [AerialLocation]
    let assetIDs: Set<String>

    init(majorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
         manifestURLs: [URL]? = nil, videoDirectories: [URL]? = nil, thumbnailDirectories: [URL]? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let user = support.appendingPathComponent("com.apple.wallpaper/aerials", isDirectory: true)
        let system = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions/WallpaperAerialsExtension.appex/Contents/Resources")
        let legacy = URL(fileURLWithPath: "/Library/Application Support/com.apple.idleassetsd/Customer", isDirectory: true)
        usingModernCache = majorVersion >= 26
        builtInSunsetAvailable = majorVersion >= 27

        let catalogs = usingModernCache ? [
            user.appendingPathComponent("manifest/entries.json"),
            system.appendingPathComponent("entries.json")
        ] : [legacy.appendingPathComponent("entries.json")]
        let resourceRoots = usingModernCache ? [user.appendingPathComponent("manifest"), system] : [legacy]
        let videoRoots = usingModernCache ? [user.appendingPathComponent("videos")]
            : ["4KSDR240FPS", "4KHDR240FPS", "4KSDR", "4KHDR", "1080SDR"].map { legacy.appendingPathComponent($0) }
        self.videoDirectories = videoDirectories ?? videoRoots
        let previews = (usingModernCache ? [user] : [legacy]) + resourceRoots
        self.thumbnailDirectories = thumbnailDirectories ?? previews.flatMap { [$0.appendingPathComponent("thumbnails"), $0] }

        let language = Bundle.main.preferredLocalizations.first
        let namesKey = ["zh-Hans": "zh_CN", "zh-Hant": "zh_TW"][language ?? ""] ?? "en"
        clipNames = Self.localizedNames(in: resourceRoots, language: namesKey)

        let knownShots = Set(Self.landscapeSets.flatMap { $0.shots.values })
        let manifests = (manifestURLs ?? catalogs).compactMap { url in
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        }
        let entries = manifests.flatMap(\.assets).reduce(into: [String: AerialClip]()) { entries, entry in
            guard let id = UUID(uuidString: entry.id) else { return }
            let shot = entry.shotID.flatMap { knownShots.contains($0) ? $0 : nil }
                ?? Self.shotByAssetID[id.uuidString]
            if let shot {
                if let existing = entries[shot] {
                    if existing.id == id.uuidString { entries[shot] = existing.fillingMissingMetadata(from: entry) }
                } else {
                    entries[shot] = AerialClip(id: id.uuidString, shotID: shot, localizedNameKey: entry.localizedNameKey,
                                             accessibilityLabel: entry.accessibilityLabel, fourKHighFrameRate: entry.fourKHighFrameRate,
                                             fourKHDRHighFrameRate: entry.fourKHDRHighFrameRate, fourKSDR: entry.fourKSDR,
                                             fourKHDR: entry.fourKHDR, fullHDSDR: entry.fullHDSDR)
                }
            }
        }
        locations = Self.landscapeSets.compactMap { group in
            let clips = group.shots.compactMapValues { entries[$0] }
            guard !clips.isEmpty else { return nil }
            return AerialLocation(id: group.id, title: group.title, clips: clips)
        }
        assetIDs = Set(locations.flatMap { $0.clips.values.map { $0.id.uppercased() } })
    }

    private static func localizedNames(in roots: [URL], language: String) -> [String: String] {
        func read(_ url: URL) -> [String: Any] {
            guard let data = try? Data(contentsOf: url) else { return [:] }
            return (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]) ?? [:]
        }
        let modernLanguage = ["zh_CN": "zh-Hans", "zh_TW": "zh-Hant"][language] ?? language
        var result: [String: String] = [:]
        for root in roots.reversed() {
            let bundle = root.appendingPathComponent("TVIdleScreenStrings.bundle")
            for base in [bundle, bundle.appendingPathComponent("Contents/Resources")] {
                let table = read(base.appendingPathComponent("Localizable.nocache.loctable"))
                var visited = Set<String>()
                for key in ["en_US", "en", language, modernLanguage] where visited.insert(key).inserted {
                    result.merge(table[key] as? [String: String] ?? [:]) { _, newer in newer }
                    let directory = base.appendingPathComponent(key + ".lproj")
                    for name in ["Localizable.strings", "Localizable.nocache.strings"] {
                        result.merge(read(directory.appendingPathComponent(name)).compactMapValues { $0 as? String }) { _, newer in newer }
                    }
                }
            }
        }
        return result
    }

    func thumbnail(for clip: AerialClip) -> URL? {
        for directory in thumbnailDirectories {
            for pathExtension in ["png", "jpg", "heic"] {
                let url = directory.appendingPathComponent(clip.id).appendingPathExtension(pathExtension)
                if FileManager.default.isReadableFile(atPath: url.path) { return url }
            }
        }
        return nil
    }

    func name(for clip: AerialClip) -> String {
        clip.localizedNameKey.flatMap { clipNames[$0] } ?? clip.accessibilityLabel ?? clip.shotID ?? clip.id
    }

    func localVideo(for clip: AerialClip) -> URL? {
        if builtInSunsetAvailable, clip.shotID == "GG_A_SUNSET", Self.isVideo(defaultSunset) { return defaultSunset }
        return videoDirectories.lazy.map { $0.appendingPathComponent(clip.id + ".mov") }.first(where: Self.isVideo)
    }

    func download(for clip: AerialClip) -> AerialDownload? {
        for (format, source) in clip.downloads {
            let directory = usingModernCache ? videoDirectories.first
                : videoDirectories.first { $0.lastPathComponent == format }
            if let directory, let source, AerialDownload.isAppleURL(source) {
                return AerialDownload(clip: clip, source: source,
                                      destination: directory.appendingPathComponent(clip.id + ".mov"))
            }
        }
        return nil
    }

    static func isVideo(_ url: URL) -> Bool {
        guard let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize), bytes > 1_000_000,
              let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        guard let header = try? file.read(upToCount: 12), header.count == 12 else { return false }
        let atom = String(decoding: header[4..<8], as: UTF8.self)
        return ["ftyp", "moov", "mdat", "wide", "free"].contains(atom)
    }
}
