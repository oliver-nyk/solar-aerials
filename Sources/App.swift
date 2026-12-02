import AppKit
import Carbon
import CoreLocation
import ServiceManagement
import SwiftUI

private let showInDockPreference = "showInDock"

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, @preconcurrency CLLocationManagerDelegate {
    private let settings = UserDefaults.standard
    private var library = WallpaperLibrary()
    private let nativeWallpaper = NativeWallpaper()
    private let workspace = NSWorkspace.shared
    private let menu = NSMenu()
    private let settingsModel = SettingsModel()
    private let downloads = AerialDownloads()
    private let locationManager = CLLocationManager()
    private let locationPromptKey = "didStartLocationAuthorizationOnMac"
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let previewOnly = CommandLine.arguments.contains("--preview-only")

    private var schedule: SolarSchedule?
    private var macCoordinates: SolarCoordinates?
    private var locationStatus = tr("Allow location access to see local sunrise and sunset")
    private var lastLocationRequest: Date?
    private var locationTimeout: Timer?
    private var useTimeZoneEstimate = false
    private var locationPromptPending = false
    private var enabled = false
    private var syncScreenSaver = true
    private var locationID = WallpaperLibrary.defaultLocationID
    private var scheduleMode: ScheduleMode = .solar
    private var savedCustomSchedules: [String: [String: Int]] = [:]
    private var timer: Timer?
    private var lastAppliedScene: Scene?
    private var lastAttempt: (scene: Scene, time: Date)?
    private var retryAgentReload = false
    private var message: String?
    private var settingsWindow: NSWindow?

    private var aerialLocation: AerialLocation? {
        library.locations.first { $0.id == locationID } ?? library.locations.first
    }

    private var timeZoneEstimate: SolarCoordinates? {
        TimeZoneLocation.coordinates(for: .current)
    }

    private var needsLocationSettings: Bool {
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: false
        default: true
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let saved = settings.string(forKey: "landscapeLocationID") { locationID = saved }
        scheduleMode = settings.string(forKey: "scheduleMode").flatMap(ScheduleMode.init(rawValue:)) ?? .solar
        savedCustomSchedules = settings.dictionary(forKey: "customSchedules") as? [String: [String: Int]] ?? [:]
        useTimeZoneEstimate = settings.bool(forKey: "useTimeZoneLocationEstimate")
        enabled = !previewOnly && settings.bool(forKey: "nativeAutomatic")
        syncScreenSaver = settings.object(forKey: "syncScreenSaver") as? Bool ?? true
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        statusItem.menu = menu
        menu.delegate = self
        statusItem.button?.setAccessibilityLabel(appName)
        setUpApplicationMenu()

        let local = NotificationCenter.default
        local.addObserver(self, selector: #selector(environmentChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        local.addObserver(self, selector: #selector(timeEnvironmentChanged), name: .NSSystemTimeZoneDidChange, object: nil)
        local.addObserver(self, selector: #selector(timeEnvironmentChanged), name: .NSSystemClockDidChange, object: nil)
        workspace.notificationCenter.addObserver(self, selector: #selector(timeEnvironmentChanged), name: NSWorkspace.didWakeNotification, object: nil)
        workspace.notificationCenter.addObserver(self, selector: #selector(environmentChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)

        let timer = Timer(timeInterval: 10, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        refresh()
        let launchKind = NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
        if previewOnly || launchKind != AEKeyword(keyAELaunchedAsLogInItem) {
            showSettingsWindow()
        } else if enabled {
            requestLocation()
        }
        if previewOnly, CommandLine.arguments.contains("--exit-after-launch") {
            print("Settings window opened: \(settingsWindow?.isVisible == true)")
            fflush(stdout)
            NSApp.terminate(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        reloadCatalog()
        requestLocation(prompt: takeForegroundPromptRequest())
        publishSettings()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        stopLocationSearch()
    }

    @objc private func tick() {
        if enabled || settingsWindow?.isVisible == true { requestLocation() }
        refresh()
    }

    @objc private func environmentChanged() { refresh(force: true) }

    @objc private func timeEnvironmentChanged() {
        schedule = nil
        if enabled || settingsWindow?.isVisible == true { requestLocation(force: true) }
        refresh(force: true)
    }

    private func solarSchedule(at date: Date) -> SolarSchedule? {
        guard let coordinates = macCoordinates ?? (useTimeZoneEstimate ? timeZoneEstimate : nil), let aerialLocation else {
            schedule = nil
            return nil
        }
        let calendar = Calendar.autoupdatingCurrent
        if let schedule, date >= schedule.day.start, date < schedule.day.end,
           schedule.timeZone == calendar.timeZone, schedule.coordinates == coordinates {
            return schedule
        }
        let new = SolarSchedule(containing: date, calendar: calendar, coordinates: coordinates,
                                scenes: Set(aerialLocation.scenes))
        schedule = new
        return new
    }

    private var customSchedule: CustomSchedule? {
        guard let aerialLocation else { return nil }
        let saved = savedCustomSchedules[aerialLocation.id] ?? [:]
        let minutes = Dictionary(uniqueKeysWithValues: aerialLocation.scenes.compactMap { scene in
            saved[scene.rawValue].map { (scene, $0) }
        })
        return CustomSchedule(minutes: minutes) ?? CustomSchedule(minutes: CustomSchedule.defaults(for: aerialLocation.scenes))
    }

    private func scheduleState(at date: Date) -> (scene: Scene, next: WallpaperChange?)? {
        switch scheduleMode {
        case .solar: solarSchedule(at: date)?.state(at: date)
        case .custom: customSchedule?.state(at: date)
        }
    }

    private func refresh(force: Bool = false, applyOnce: Bool = false) {
        let date = Date()
        let current = scheduleState(at: date)?.scene
        defer { publishSettings(at: date) }
        let symbol = NSImage(systemSymbolName: enabled ? current?.symbol ?? "location" : "clock", accessibilityDescription: appName)
        symbol?.isTemplate = true
        statusItem.button?.image = symbol
        statusItem.button?.toolTip = enabled ? "\(appName) · \(current?.title ?? tr("No scene scheduled"))" : appName

        guard !previewOnly, enabled || applyOnce, let current else { return }
        guard force || lastAppliedScene != current else { return }
        if !force, let lastAttempt, lastAttempt.scene == current,
           date.timeIntervalSince(lastAttempt.time) >= 0, date.timeIntervalSince(lastAttempt.time) < 60 { return }
        lastAttempt = (current, date)

        guard let entry = aerialLocation?.clips[current] else {
            message = tr("%@ was not found in the system wallpaper catalog.", current.title)
            return
        }
        guard library.localVideo(for: entry) != nil else {
            message = tr("%@ isn’t downloaded yet.", library.name(for: entry))
            return
        }
        do {
            try nativeWallpaper.apply(assetID: entry.id, allowedIDs: library.assetIDs,
                                      syncScreenSaver: syncScreenSaver, retryAgentReload: retryAgentReload)
            retryAgentReload = false
            lastAppliedScene = current
            message = nil
        } catch {
            if case NativeWallpaper.ApplyError.restartFailed = error { retryAgentReload = true }
            lastAppliedScene = nil
            message = error.localizedDescription
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        add(tr("Open Settings…"), action: #selector(showSettingsWindow), icon: "macwindow")
        menu.addItem(.separator())
        let toggle = add(tr("Automatically Switch Wallpaper"), action: #selector(toggleAutomatic), icon: "clock")
        toggle.state = enabled ? .on : .off
        let currentClip = scheduleState(at: Date()).flatMap { aerialLocation?.clips[$0.scene] }
        let canApply = currentClip.flatMap { library.localVideo(for: $0) } != nil
        add(tr(syncScreenSaver ? "Apply Current Scene" : "Apply Current Wallpaper"),
            action: canApply ? #selector(applyNow) : nil, icon: "photo")
        menu.addItem(.separator())
        add(tr("Quit %@", appName), action: #selector(quit), key: "q")
    }

    private func setUpApplicationMenu() {
        let main = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu(title: appName)
        applicationMenu.addItem(withTitle: tr("About %@", appName), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let settings = applicationMenu.addItem(withTitle: tr("Settings…"), action: #selector(showSettingsWindow), keyEquivalent: ",")
        settings.target = self
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: tr("Quit %@", appName), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        main.addItem(applicationItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: tr("Edit"))
        editMenu.addItem(withTitle: tr("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: tr("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: tr("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: tr("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: tr("Window"))
        windowMenu.addItem(withTitle: tr("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: tr("Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    @objc private func showSettingsWindow() {
        if settingsWindow == nil {
            let actions = SettingsActions(
                selectLocation: { [weak self] in self?.selectLocation($0) },
                selectScheduleMode: { [weak self] in self?.selectScheduleMode($0) },
                saveCustomSchedule: { [weak self] in self?.saveCustomSchedule($0, for: $1) },
                toggleAutomatic: { [weak self] in self?.toggleAutomatic() },
                setScreenSaverSync: { [weak self] in self?.setScreenSaverSync($0) },
                toggleLogin: { [weak self] in self?.toggleLogin() },
                setDockVisibility: { [weak self] in self?.setDockVisibility($0) },
                openLocationSettings: { [weak self] in self?.openLocationSettings() },
                retryLocation: { [weak self] in self?.requestLocation(force: true); self?.publishSettings() },
                toggleTimeZoneEstimate: { [weak self] in self?.toggleTimeZoneEstimate() },
                apply: { [weak self] in self?.applyNow() },
                openWallpaperSettings: { [weak self] in self?.openWallpaperSettings() },
                prepareDownloads: { [weak self] in self?.prepareDownloads($0) },
                startDownloads: { [weak self] in self?.startDownloads($0) }
            )
            publishCatalog()
            let view = SettingsView(model: settingsModel, downloads: downloads, actions: actions)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = appName
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 590, height: 520)
            window.setContentSize(NSSize(width: 720, height: 640))
            let frameName = "GoldenGateSettings"
            if !window.setFrameUsingName(frameName) { window.center() }
            window.setFrameAutosaveName(frameName)
            settingsWindow = window
        }

        locationPromptPending = true
        NSApp.activate()
        if settingsWindow?.isMiniaturized == true { settingsWindow?.deminiaturize(nil) }
        settingsWindow?.makeKeyAndOrderFront(nil)
        requestLocation(prompt: takeForegroundPromptRequest())
        publishSettings()
    }

    private func reloadCatalog() {
        let updated = WallpaperLibrary()
        let changed = updated.locations != library.locations
        library = updated
        if changed {
            schedule = nil
            lastAppliedScene = nil
            message = nil
            publishCatalog()
            refresh(force: true)
        }
    }

    private func publishCatalog() {
        var catalog = SettingsCatalog(locations: library.locations)
        for clip in library.locations.flatMap({ $0.clips.values }) {
            if let url = library.thumbnail(for: clip), let image = NSImage(contentsOf: url) {
                catalog.thumbnails[clip.id] = image
            }
            catalog.clipNames[clip.id] = library.name(for: clip)
            if library.download(for: clip) != nil { catalog.downloadableIDs.insert(clip.id) }
        }
        settingsModel.catalog = catalog
    }

    private func prepareDownloads(_ clips: [AerialClip]) {
        downloads.prepare(clips.compactMap { library.download(for: $0) }, library: library)
        publishSettings()
    }

    private func startDownloads(_ plan: AerialDownloadPlan) {
        downloads.start(plan, library: library) { [weak self] clip in
            guard let self else { return }
            if let current = scheduleState(at: Date())?.scene, aerialLocation?.clips[current]?.id == clip.id {
                message = nil
                refresh(force: true)
            } else {
                publishSettings()
            }
        }
        publishSettings()
    }

    private func takeForegroundPromptRequest() -> Bool {
        guard locationPromptPending, NSApp.isActive else { return false }
        locationPromptPending = false
        return true
    }

    private func publishSettings(at date: Date = Date()) {
        guard settingsWindow?.isVisible == true else { return }
        let current = scheduleState(at: date)
        let next = current?.next.map { format($0, from: date) }
        let clips = aerialLocation?.clips ?? [:]
        let customMinutes = customSchedule?.minutes ?? [:]
        let solar = scheduleMode == .solar ? solarSchedule(at: date) : nil
        let solarTimes = solar.map {
            tr("Sunrise %@ · Sunset %@", clock($0.sunrise), clock($0.sunset)) + " · "
                + tr("Civil Dusk %@", clock($0.dusk))
        }
        let times: [Scene: String]
        if scheduleMode == .custom {
            times = customMinutes.mapValues { CustomSchedule.label(for: $0) }
        } else {
            times = Dictionary(uniqueKeysWithValues: clips.keys.map { ($0, clock(solar?.startTime(for: $0))) })
        }
        let usingEstimate = macCoordinates == nil && useTimeZoneEstimate && timeZoneEstimate != nil
        let readyVideos = Set(clips.compactMap { library.localVideo(for: $0.value) != nil ? $0.key : nil })
        let locationDetail = macCoordinates != nil ? tr("Location access is enabled")
            : usingEstimate ? tr("Estimated from the time zone · %@", TimeZone.current.identifier) : locationStatus
        let snapshot = SettingsSnapshot(
            locationID: aerialLocation?.id ?? "",
            automatic: enabled,
            scheduleMode: scheduleMode,
            customMinutes: customMinutes,
            loginStatus: SMAppService.mainApp.status,
            scene: current?.scene,
            nextScene: next,
            times: times,
            solarTimes: solarTimes,
            readyVideos: readyVideos,
            location: locationDetail,
            needsLocationSettings: needsLocationSettings,
            canRetryLocation: macCoordinates == nil && !needsLocationSettings,
            locating: locationTimeout != nil,
            offersTimeZoneEstimate: macCoordinates == nil && timeZoneEstimate != nil,
            usingTimeZoneEstimate: usingEstimate,
            wallpaperMessage: message,
            showInDock: NSApp.activationPolicy() == .regular,
            syncScreenSaver: syncScreenSaver,
            setupCheck: setupCheck(current: current, readyVideos: readyVideos, usingEstimate: usingEstimate)
        )
        if settingsModel.snapshot != snapshot { settingsModel.snapshot = snapshot }
    }

    private func setupCheck(current: (scene: Scene, next: WallpaperChange?)?, readyVideos: Set<Scene>,
                            usingEstimate: Bool) -> SetupCheck? {
        guard let aerialLocation else { return .catalog }
        switch nativeWallpaper.selectionStatus(allowedIDs: library.assetIDs, syncScreenSaver: syncScreenSaver) {
        case .needsAerial: return .systemAerial
        case .unavailable: return .systemUnavailable
        case .ready: break
        }
        if scheduleMode == .solar, macCoordinates == nil, !usingEstimate { return .location }
        guard let current else { return nil }
        for scene in [current.scene, current.next?.scene].compactMap({ $0 }) where !readyVideos.contains(scene) {
            if let clip = aerialLocation.clips[scene] {
                let canDownload = library.download(for: clip)?.writableDirectory != nil
                return .video(scene, canDownload: canDownload)
            }
        }
        return nil
    }

    private func format(_ next: WallpaperChange, from date: Date) -> String {
        let prefix = Calendar.autoupdatingCurrent.isDate(date, inSameDayAs: next.time)
            ? "" : next.time.formatted(.dateTime.month().day()) + " "
        return "\(prefix)\(clock(next.time)) · \(next.scene.title)"
    }

    private func selectLocation(_ id: String) {
        guard library.locations.contains(where: { $0.id == id }), aerialLocation?.id != id else { return }
        locationID = id
        settings.set(id, forKey: "landscapeLocationID")
        schedule = nil
        lastAppliedScene = nil
        message = nil
        refresh(force: true)
    }

    private func selectScheduleMode(_ mode: ScheduleMode) {
        guard mode != scheduleMode else { return }
        scheduleMode = mode
        settings.set(mode.rawValue, forKey: "scheduleMode")
        message = nil
        if mode == .solar { requestLocation() } else { stopLocationSearch() }
        refresh(force: true)
    }

    private func saveCustomSchedule(_ minutes: [Scene: Int], for locationID: String) {
        guard let location = library.locations.first(where: { $0.id == locationID }),
              minutes.keys.allSatisfy(location.scenes.contains),
              CustomSchedule(minutes: minutes) != nil else { return }
        savedCustomSchedules[locationID] = Dictionary(uniqueKeysWithValues: minutes.map { ($0.key.rawValue, $0.value) })
        settings.set(savedCustomSchedules, forKey: "customSchedules")
        message = nil
        refresh(force: true)
    }

    private func clock(_ date: Date?) -> String {
        guard let date else { return "—" }
        let parts = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    @discardableResult
    private func add(_ title: String, action: Selector? = nil, icon: String? = nil, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if let action { item.action = action; item.target = self }
        if let icon { item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
        menu.addItem(item)
        return item
    }

    @objc private func toggleAutomatic() {
        guard !previewOnly else { return }
        enabled.toggle()
        settings.set(enabled, forKey: "nativeAutomatic")
        message = nil
        if enabled { requestLocation() }
        refresh(force: true)
    }

    private func setScreenSaverSync(_ enabled: Bool) {
        guard !previewOnly, enabled != syncScreenSaver else { return }
        syncScreenSaver = enabled
        settings.set(enabled, forKey: "syncScreenSaver")
        message = nil
        refresh(force: true)
    }

    @objc private func applyNow() {
        message = nil
        refresh(force: true, applyOnce: true)
    }

    @objc private func openWallpaperSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
            workspace.open(url)
        }
    }

    @objc private func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocationServices") {
            workspace.open(url)
        }
    }

    private func toggleTimeZoneEstimate() {
        useTimeZoneEstimate.toggle()
        settings.set(useTimeZoneEstimate, forKey: "useTimeZoneLocationEstimate")
        refresh(force: true)
    }

    private func requestLocation(force: Bool = false, prompt: Bool = false) {
        guard !previewOnly else { return }
        switch locationManager.authorizationStatus {
        case .notDetermined:
            stopLocationSearch()
            macCoordinates = nil
            locationStatus = tr("Allow location access to see local sunrise and sunset")
            if prompt, !settings.bool(forKey: locationPromptKey) {
                settings.set(true, forKey: locationPromptKey)
                lastLocationRequest = Date()
                // Starting a location service lets macOS present its own authorization prompt.
                locationManager.requestLocation()
            }
        case .authorizedAlways, .authorizedWhenInUse:
            guard scheduleMode == .solar else { return }
            guard locationTimeout == nil else { return }
            let now = Date()
            let interval: TimeInterval = macCoordinates == nil ? 60 : 30 * 60
            if !force, let lastLocationRequest,
               now >= lastLocationRequest, now.timeIntervalSince(lastLocationRequest) < interval { return }
            lastLocationRequest = now
            if macCoordinates == nil { locationStatus = tr("Finding your location…") }
            let deadline = Timer(timeInterval: 45, target: self, selector: #selector(locationSearchTimedOut),
                                 userInfo: nil, repeats: false)
            RunLoop.main.add(deadline, forMode: .common)
            locationTimeout = deadline
            locationManager.startUpdatingLocation()
        case .denied, .restricted:
            stopLocationSearch()
            macCoordinates = nil
            lastLocationRequest = nil
            locationStatus = tr("Allow %@ to access your location in System Settings", appName)
        @unknown default:
            stopLocationSearch()
            macCoordinates = nil
            lastLocationRequest = nil
            locationStatus = tr("Location is temporarily unavailable")
        }
    }

    private func stopLocationSearch() {
        guard let locationTimeout else { return }
        locationTimeout.invalidate()
        self.locationTimeout = nil
        locationManager.stopUpdatingLocation()
    }

    @objc private func locationSearchTimedOut() {
        stopLocationSearch()
        lastLocationRequest = Date()
        locationStatus = tr("macOS couldn't determine your location. Try turning on Wi-Fi.")
        refresh()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if !needsLocationSettings && locationTimeout == nil { locationManager.stopUpdatingLocation() }
        lastLocationRequest = nil
        requestLocation()
        refresh()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard !previewOnly, scheduleMode == .solar, !needsLocationSettings else { return }
        guard let location = locations.reversed().first(where: {
            $0.horizontalAccuracy >= 0 && abs($0.timestamp.timeIntervalSinceNow) < 3600
        }),
              location.horizontalAccuracy >= 0,
              abs(location.timestamp.timeIntervalSinceNow) < 3600,
              let coordinates = SolarCoordinates(
                latitude: (location.coordinate.latitude * 100).rounded() / 100,
                longitude: (location.coordinate.longitude * 100).rounded() / 100
              )
        else {
            return
        }
        stopLocationSearch()
        lastLocationRequest = Date()
        macCoordinates = coordinates
        refresh()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard !previewOnly, scheduleMode == .solar else { return }
        let code = (error as? CLError)?.code
        if needsLocationSettings {
            requestLocation()
        } else if code == .locationUnknown && locationTimeout != nil {
            return
        } else {
            stopLocationSearch()
            lastLocationRequest = Date()
            locationStatus = code == .network
                ? tr("macOS location services reported a network error.")
                : tr("macOS couldn't determine your location. Try turning on Wi-Fi.")
        }
        refresh()
    }

    @objc private func toggleLogin() {
        guard !previewOnly else { return }
        defer { publishSettings() }
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            showAlert(tr("Couldn't change the login item"), tr("Move the app to Applications and try again.\n%@", error.localizedDescription))
        }
    }

    private func setDockVisibility(_ visible: Bool) {
        guard !previewOnly else { return }
        guard NSApp.setActivationPolicy(visible ? .regular : .accessory) else {
            showAlert(tr("Couldn't change Dock visibility"), tr("macOS couldn't change how this app appears in the Dock."))
            return
        }
        settings.set(visible, forKey: showInDockPreference)
        if let window = settingsWindow, window.isVisible {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
        publishSettings()
    }

    private func showAlert(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

@main
struct GoldenGateClock {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--inspect-assets") {
            let library = WallpaperLibrary()
            for location in library.locations {
                let clips = location.scenes.compactMap { location.clips[$0] }
                let details = clips.map { "\(library.name(for: $0)) [\(library.localVideo(for: $0) == nil ? tr("Not downloaded") : tr("On this Mac"))]" }
                print("\(location.title): \(details.joined(separator: ", "))")
            }
            exit(library.locations.isEmpty ? 1 : 0)
        }

        let lock: SingleInstanceLock?
        if CommandLine.arguments.contains("--preview-only") {
            lock = nil
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let directory = support.appendingPathComponent("Golden Gate Clock", isDirectory: true)
            switch SingleInstanceLock.acquire(in: directory) {
            case .acquired(let acquired):
                // Older releases do not hold a lock. Respect an already running copy.
                if let legacy = otherInstance(olderBuildOnly: true) {
                    reopen(legacy)
                    return
                }
                lock = acquired
            case .alreadyRunning:
                if let running = otherInstance() { reopen(running) }
                return
            case .unavailable:
                if let running = otherInstance() {
                    reopen(running)
                    return
                }
                lock = nil
            }
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        let showInDock = UserDefaults.standard.bool(forKey: showInDockPreference)
        app.setActivationPolicy(showInDock ? .regular : .accessory)
        app.delegate = delegate
        withExtendedLifetime(lock) { app.run() }
    }

    @MainActor private static func otherInstance(olderBuildOnly: Bool = false) -> NSRunningApplication? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        let thisBuild = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init) ?? 0
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { candidate in
            guard candidate.processIdentifier != ProcessInfo.processInfo.processIdentifier, !candidate.isTerminated else {
                return false
            }
            if !olderBuildOnly { return true }
            let otherBuild = candidate.bundleURL.flatMap { Bundle(url: $0) }?
                .object(forInfoDictionaryKey: "CFBundleVersion") as? String
            return otherBuild.flatMap(Int.init).map { $0 < thisBuild } ?? false
        }
    }

    @MainActor private static func reopen(_ running: NSRunningApplication) {
        guard let bundle = running.bundleURL else {
            running.activate()
            return
        }
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        opener.arguments = [bundle.path]
        do {
            try opener.run()
            opener.waitUntilExit()
            if opener.terminationStatus != 0 { running.activate() }
        } catch {
            running.activate()
        }
    }
}
