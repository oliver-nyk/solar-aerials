import Foundation

struct NativeWallpaper {
    enum SelectionStatus {
        case ready, needsAerial, unavailable
    }

    enum ApplyError: LocalizedError {
        case unsupportedStore, noLandscapeSelection(includingScreenSaver: Bool), storeChanged, restartFailed

        var errorDescription: String? {
            switch self {
            case .unsupportedStore: tr("Couldn't read the wallpaper settings for this macOS version.")
            case .noLandscapeSelection(let includingScreenSaver):
                includingScreenSaver ? tr("First select a supported aerial for your wallpaper or screen saver.")
                    : tr("First select a supported aerial in System Settings > Wallpaper.")
            case .storeChanged: tr("macOS is updating the wallpaper settings. The app will retry shortly.")
            case .restartFailed: tr("The wallpaper settings were updated. Log in again to load them.")
            }
        }
    }

    private let indexURL: URL

    init(indexURL: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.indexURL = indexURL ?? support.appendingPathComponent("com.apple.wallpaper/Store/Index.plist")
    }

    func selectionStatus(allowedIDs: Set<String>, syncScreenSaver: Bool) -> SelectionStatus {
        do {
            let data = try Data(contentsOf: indexURL)
            let selection = try Self.replacingSelection(in: data, with: nil, allowedIDs: allowedIDs,
                                                        syncScreenSaver: syncScreenSaver)
            return selection.matched > 0 ? .ready : .needsAerial
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .needsAerial
        } catch {
            return .unavailable
        }
    }

    func apply(assetID: String, allowedIDs: Set<String>, syncScreenSaver: Bool, retryAgentReload: Bool) throws {
        let original = try Data(contentsOf: indexURL)
        let update = try Self.replacingSelection(in: original, with: assetID.uppercased(),
                                                 allowedIDs: allowedIDs, syncScreenSaver: syncScreenSaver)
        guard update.matched > 0 else { throw ApplyError.noLandscapeSelection(includingScreenSaver: syncScreenSaver) }
        if let data = update.data {
            // System Settings can update the index at the same time.
            guard try Data(contentsOf: indexURL) == original else { throw ApplyError.storeChanged }
            try data.write(to: indexURL, options: .atomic)
            try reloadWallpaperAgent()
        } else if retryAgentReload {
            try reloadWallpaperAgent()
        }
    }

    static func replacingSelection(in data: Data, with assetID: String?, allowedIDs: Set<String>,
                                   syncScreenSaver: Bool) throws
        -> (data: Data?, matched: Int) {
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard assetID.map(allowedIDs.contains) ?? true,
              var index = try PropertyListSerialization.propertyList(from: data, format: &format) as? [String: Any],
              index["SystemDefault"] != nil || index["Spaces"] != nil else {
            throw ApplyError.unsupportedStore
        }

        var matched = 0
        var edited = false
        let setAt = Date()
        let provider = "com.apple.wallpaper.choice.aerials"
        typealias Record = [String: Any]

        func selection(in record: Record?) -> (content: Record, choice: Record, configuration: Record, id: String)? {
            guard let content = record?["Content"] as? Record,
                  content["Shuffle"] == nil || content["Shuffle"] as? String == "$null",
                  let choices = content["Choices"] as? [Record], choices.count == 1,
                  let choice = choices.first, choice["Provider"] as? String == provider,
                  let data = choice["Configuration"] as? Data,
                  let configuration = try? PropertyListSerialization.propertyList(from: data, format: nil) as? Record,
                  let id = configuration["assetID"] as? String else { return nil }
            return (content, choice, configuration, id.uppercased())
        }

        func updateAerial(_ original: Record, _ selected: (content: Record, choice: Record, configuration: Record, id: String),
                          assetID: String) throws -> Record {
            var selected = selected
            selected.configuration["assetID"] = assetID
            selected.choice["Configuration"] = try PropertyListSerialization.data(
                fromPropertyList: selected.configuration, format: .binary, options: 0)
            selected.content["Choices"] = [selected.choice]
            var record = original
            record["Content"] = selected.content
            record["LastSet"] = setAt
            edited = true
            return record
        }

        func makeScreenSaver(from original: Record?, assetID: String) throws -> Record {
            let configuration = try PropertyListSerialization.data(fromPropertyList: ["assetID": assetID],
                                                                   format: .binary, options: 0)
            let choice: Record = ["Provider": provider, "Configuration": configuration, "Files": []]
            var record = original ?? [:]
            record["Content"] = ["Choices": [choice], "EncodedOptionValues": "$null", "Shuffle": "$null"]
            record["LastSet"] = setAt
            if record["LastUse"] == nil { record["LastUse"] = setAt }
            edited = true
            return record
        }

        func update(_ entry: [String: Any]) throws -> [String: Any] {
            var result = entry
            if entry["Type"] as? String == "linked",
               let linked = entry["Linked"] as? Record, let selected = selection(in: linked),
               allowedIDs.contains(selected.id) {
                matched += 1
                guard let assetID, selected.id != assetID else { return result }
                let updated = try updateAerial(linked, selected, assetID: assetID)
                if syncScreenSaver {
                    result["Linked"] = updated
                } else {
                    result.removeValue(forKey: "Linked")
                    result["Type"] = "individual"
                    result["Desktop"] = updated
                    result["Idle"] = linked
                }
                return result
            }

            let desktop = entry["Type"] as? String == "idle" ? nil : entry["Desktop"] as? Record
            let desktopSelection = selection(in: desktop)
            let idle = entry["Idle"] as? Record
            let idleSelection = selection(in: idle)
            let managesDesktop = desktopSelection.map { allowedIDs.contains($0.id) } ?? false
            let managesIdle = idleSelection.map { allowedIDs.contains($0.id) } ?? false
            if let desktop, let desktopSelection, managesDesktop {
                matched += 1
                if let assetID, desktopSelection.id != assetID {
                    result["Desktop"] = try updateAerial(desktop, desktopSelection, assetID: assetID)
                }
            }
            if syncScreenSaver && (managesDesktop || managesIdle) {
                if !managesDesktop { matched += 1 }
                guard let assetID else { return result }
                if idleSelection?.id != assetID {
                    if let idle, let idleSelection {
                        result["Idle"] = try updateAerial(idle, idleSelection, assetID: assetID)
                    } else {
                        result["Idle"] = try makeScreenSaver(from: idle, assetID: assetID)
                    }
                }
                if managesDesktop && entry["Type"] as? String != "individual" {
                    result["Type"] = "individual"
                    edited = true
                }
            }
            return result
        }

        if let entry = index["SystemDefault"] as? [String: Any] {
            index["SystemDefault"] = try update(entry)
        }
        if let entry = index["AllSpacesAndDisplays"] as? [String: Any] {
            index["AllSpacesAndDisplays"] = try update(entry)
        }
        if let displays = index["Displays"] as? [String: [String: Any]] {
            index["Displays"] = try displays.mapValues(update)
        }
        if let spaces = index["Spaces"] as? [String: [String: Any]] {
            index["Spaces"] = try spaces.mapValues { space in
                var result = space
                if let entry = space["Default"] as? [String: Any] {
                    result["Default"] = try update(entry)
                }
                if let displays = space["Displays"] as? [String: [String: Any]] {
                    result["Displays"] = try displays.mapValues(update)
                }
                return result
            }
        }
        // macOS may store a separate, all-displays screen saver at this level.
        if let assetID, syncScreenSaver && matched > 0,
           var global = index["AllSpacesAndDisplays"] as? Record, global["Type"] as? String == "idle",
           let idle = global["Idle"] as? Record, selection(in: idle)?.id != assetID {
            global["Idle"] = try makeScreenSaver(from: idle, assetID: assetID)
            index["AllSpacesAndDisplays"] = global
        }
        return (edited ? try PropertyListSerialization.data(fromPropertyList: index, format: format, options: 0) : nil, matched)
    }

    private func reloadWallpaperAgent() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["-TERM", "-u", NSUserName(), "WallpaperAgent"]
        process.environment = ["LC_ALL": "C"]
        let output = Pipe()
        process.standardError = output
        do { try process.run() } catch { throw ApplyError.restartFailed }
        process.waitUntilExit()
        let diagnostic = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard process.terminationStatus == 0 || diagnostic.contains("No matching processes") else {
            throw ApplyError.restartFailed
        }
    }
}
