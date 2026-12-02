import ServiceManagement
import SwiftUI

enum SetupCheck: Equatable {
    case catalog, systemAerial, systemUnavailable, location
    case video(Scene, canDownload: Bool)
}

struct SettingsSnapshot: Equatable {
    var locationID = ""
    var automatic = false
    var scheduleMode: ScheduleMode = .solar
    var customMinutes: [Scene: Int] = [:]
    var loginStatus: SMAppService.Status = .notRegistered
    var scene: Scene?
    var nextScene: String?
    var times: [Scene: String] = [:]
    var solarTimes: String?
    var readyVideos: Set<Scene> = []
    var location = tr("Allow location access to see local sunrise and sunset")
    var needsLocationSettings = true
    var canRetryLocation = false
    var locating = false
    var offersTimeZoneEstimate = false
    var usingTimeZoneEstimate = false
    var wallpaperMessage: String?
    var showInDock = false
    var syncScreenSaver = true
    var setupCheck: SetupCheck?
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var snapshot = SettingsSnapshot()
    @Published var editingSchedule: CustomScheduleDraft?
    @Published var catalog = SettingsCatalog()
}

struct SettingsCatalog {
    var locations: [AerialLocation] = []
    var thumbnails: [String: NSImage] = [:]
    var clipNames: [String: String] = [:]
    var downloadableIDs: Set<String> = []
}

struct SettingsActions {
    let selectLocation: (String) -> Void
    let selectScheduleMode: (ScheduleMode) -> Void
    let saveCustomSchedule: ([Scene: Int], String) -> Void
    let toggleAutomatic: () -> Void
    let setScreenSaverSync: (Bool) -> Void
    let toggleLogin: () -> Void
    let setDockVisibility: (Bool) -> Void
    let openLocationSettings: () -> Void
    let retryLocation: () -> Void
    let toggleTimeZoneEstimate: () -> Void
    let apply: () -> Void
    let openWallpaperSettings: () -> Void
    let prepareDownloads: ([AerialClip]) -> Void
    let startDownloads: (AerialDownloadPlan) -> Void
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var downloads: AerialDownloads
    let actions: SettingsActions

    private var state: SettingsSnapshot { model.snapshot }
    private var locations: [AerialLocation] { model.catalog.locations }
    private var thumbnails: [String: NSImage] { model.catalog.thumbnails }
    private var clipNames: [String: String] { model.catalog.clipNames }
    private var selectedLocation: AerialLocation? { locations.first { $0.id == state.locationID } }
    private var scheduledScenes: [Scene] {
        (selectedLocation?.scenes ?? []).filter { state.scheduleMode == .solar || state.customMinutes[$0] != nil }
    }

    private var missingScheduledClips: [AerialClip] {
        scheduledScenes.compactMap { scene in
            state.readyVideos.contains(scene) ? nil : selectedLocation?.clips[scene]
        }
    }

    var body: some View {
        ScrollView { content }
            .frame(minWidth: 590, idealWidth: 720, minHeight: 520, idealHeight: 650)
            .background(Color(nsColor: .windowBackgroundColor))
            .sheet(item: $model.editingSchedule) { draft in
                CustomScheduleEditor(draft: draft, save: { actions.saveCustomSchedule($0, draft.location.id) },
                                     dismiss: { model.editingSchedule = nil })
            }
            .sheet(item: $downloads.proposal) { plan in
                downloadConfirmation(plan)
            }
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let check = state.setupCheck {
                setupCheckCard(check)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text(tr("Setup Check")).fontWeight(.medium)
                    Spacer()
                    Text(tr("Ready")).foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)
            }
            overview
            scenes
            settings
        }
        .frame(maxWidth: 800)
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    private func setupCheckCard(_ check: SetupCheck) -> some View {
        settingsRow(tr("Setup Check"), detail: setupDetail(check), icon: "checklist") {
            switch check {
            case .catalog, .systemAerial, .systemUnavailable:
                Button(tr("Open Wallpaper Settings"), action: actions.openWallpaperSettings)
                    .aerialButtonStyle()
            case .location:
                Button(tr("Custom Times")) { actions.selectScheduleMode(.custom) }
                    .aerialButtonStyle()
                if state.needsLocationSettings {
                    Button(tr("Open Location Settings"), action: actions.openLocationSettings)
                        .aerialButtonStyle()
                } else {
                    Button(tr("Retry Location"), action: actions.retryLocation)
                        .aerialButtonStyle()
                        .disabled(state.locating)
                }
            case .video(let scene, let canDownload):
                if let clip = selectedLocation?.clips[scene], canDownload {
                    if downloads.activeIDs.contains(clip.id) {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(tr("Download…")) { actions.prepareDownloads([clip]) }
                            .aerialButtonStyle()
                            .disabled(downloads.busy)
                    }
                } else {
                    Button(tr("Open Wallpaper Settings"), action: actions.openWallpaperSettings)
                        .aerialButtonStyle()
                }
            }
        }
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func setupDetail(_ check: SetupCheck) -> String {
        switch check {
        case .catalog:
            tr("No supported aerials are available yet. Open Wallpaper settings to load this Mac’s catalog.")
        case .systemAerial:
            tr("Choose a supported Apple aerial in System Settings → Wallpaper.")
        case .systemUnavailable:
            tr("Couldn't read the wallpaper settings for this macOS version.")
        case .location:
            state.locating ? tr("Waiting for location") : tr("Use your location for sunrise and sunset, or choose custom times.")
        case .video(let scene, _):
            if let clip = selectedLocation?.clips[scene], downloads.activeIDs.contains(clip.id) {
                tr("Downloading %@ for your schedule.", scene.title)
            } else {
                tr("Download %@ for your schedule.", scene.title)
            }
        }
    }

    @ViewBuilder
    private var overview: some View {
        if #available(macOS 26.0, *) {
            overviewContent
                .padding(20)
                .frame(minHeight: 142)
                .environment(\.colorScheme, .dark)
                .background { overviewBackdrop }
                .clipShape(.rect(cornerRadius: 24))
        } else {
            overviewContent
                .padding(16)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
                .overlay {
                    RoundedRectangle(cornerRadius: 15).strokeBorder(.quaternary, lineWidth: 1)
                }
        }
    }

    private var overviewBackdrop: some View {
        let cover = state.scene.flatMap { selectedLocation?.clips[$0] }
            .flatMap { thumbnails[$0.id] }
            ?? scheduledScenes.lazy.compactMap { selectedLocation?.clips[$0] }
                .compactMap { thumbnails[$0.id] }.first
        return GeometryReader { geometry in
            ZStack {
                if let cover {
                    Image(nsImage: cover)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.83), location: 0),
                        .init(color: .black.opacity(0.65), location: 0.55),
                        .init(color: .black.opacity(0.22), location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                } else {
                    LinearGradient(colors: [Color(red: 0.09, green: 0.13, blue: 0.20),
                                            Color(red: 0.26, green: 0.18, blue: 0.23)],
                                   startPoint: .leading, endPoint: .trailing)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var overviewContent: some View {
        HStack(spacing: 16) {
            overviewSymbol

            VStack(alignment: .leading, spacing: 4) {
                Text(state.scene.map { tr("Current Scene · %@", $0.title) }
                     ?? (state.scheduleMode == .solar ? tr("Waiting for location") : tr("No scene scheduled")))
                    .font(.title2.weight(.semibold))
                Text(state.automatic ? state.nextScene.map { tr("Next Change · %@", $0) }
                     ?? (state.scene == nil && state.scheduleMode == .solar
                         ? tr("Enable location access to start switching") : tr("No upcoming change"))
                     : tr("Automatic switching is paused"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button(tr(state.syncScreenSaver ? "Apply Current Scene" : "Apply Current Wallpaper"), action: actions.apply)
                .aerialButtonStyle(prominent: true)
                .disabled(state.scene == nil || state.scene.map { !state.readyVideos.contains($0) } == true)
        }
    }

    @ViewBuilder
    private var overviewSymbol: some View {
        let symbol = Image(systemName: state.scene?.symbol ?? "sun.horizon")
            .font(.system(size: 28, weight: .medium))
            .foregroundStyle(.orange)
            .frame(width: 54, height: 54)
            .accessibilityHidden(true)
        if #available(macOS 26.0, *) {
            symbol.glassEffect(.regular, in: .rect(cornerRadius: 16))
        } else {
            symbol.background(.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var scenes: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(tr("Today's Changes"))
                    .font(.headline)
                Spacer()
                Picker(tr("Landscape"), selection: Binding(get: { state.locationID }, set: actions.selectLocation)) {
                    ForEach(locations) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .disabled(locations.isEmpty)
            }
            if let selectedLocation {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(scheduledScenes, id: \.self) { scene in
                        if let clip = selectedLocation.clips[scene] {
                            sceneCard(scene, clip: clip)
                        }
                    }
                    if scheduledScenes.count < 4 { Spacer(minLength: 0) }
                }
                downloadControls
            } else {
                Text(tr("No supported aerials are available yet. Open Wallpaper settings to load this Mac’s catalog."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let message = state.wallpaperMessage {
                Label(message, systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var downloadControls: some View {
        let downloadable = missingScheduledClips.filter { model.catalog.downloadableIDs.contains($0.id) }
        return VStack(alignment: .leading, spacing: 6) {
            if !downloadable.isEmpty || downloads.estimating {
                HStack(spacing: 10) {
                    Button(tr("Download Missing Videos…")) { actions.prepareDownloads(downloadable) }
                        .aerialButtonStyle()
                        .disabled(downloads.busy || downloadable.isEmpty)
                    if downloads.estimating {
                        ProgressView().controlSize(.small)
                        Text(tr("Checking download size…")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if downloadable.count < missingScheduledClips.count {
                Text(tr("Some videos can be downloaded in System Wallpaper Settings."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let notice = downloads.notice {
                Label(notice, systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func downloadConfirmation(_ plan: AerialDownloadPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(plan.jobs.count == 1 ? tr("Download Aerial Video?") : tr("Download Aerial Videos?"))
                .font(.headline)
            Text(plan.jobs.map { clipNames[$0.clip.id] ?? $0.clip.accessibilityLabel ?? $0.clip.id }.joined(separator: "\n"))
                .foregroundStyle(.secondary)
            Text(plan.sizeDescription)
            HStack {
                Spacer()
                Button(tr("Cancel")) { downloads.proposal = nil }
                    .aerialButtonStyle()
                    .keyboardShortcut(.cancelAction)
                Button(tr("Download")) { actions.startDownloads(plan) }
                    .aerialButtonStyle(prominent: true)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 360, idealWidth: 420)
    }

    private func sceneCard(_ scene: Scene, clip: AerialClip) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geometry in
                ZStack {
                    if let thumbnail = thumbnails[clip.id] {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(.quaternary)
                        Image(systemName: scene.symbol)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    if state.scene == scene {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                    }
                }
            }
            .aspectRatio(1.72, contentMode: .fit)
            .accessibilityHidden(true)

            HStack {
                Text(scene.title).font(.subheadline.weight(.medium))
                Spacer(minLength: 4)
                Text(state.times[scene] ?? "—")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            if state.readyVideos.contains(scene) {
                Label(tr("Available"), systemImage: "checkmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
            } else if downloads.activeIDs.contains(clip.id) {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.small)
                    Text(tr("Downloading")).font(.caption)
                }
                .accessibilityElement(children: .combine)
            } else {
                Label(tr("Not Downloaded"), systemImage: "arrow.down.circle")
                    .font(.caption).foregroundStyle(.secondary)
                if let failure = downloads.failures[clip.id] {
                    Text(tr("Download Failed"))
                        .font(.caption).foregroundStyle(.secondary)
                        .help(failure)
                        .accessibilityHint(failure)
                }
                if model.catalog.downloadableIDs.contains(clip.id) {
                    Button(tr(downloads.failures[clip.id] == nil ? "Download…" : "Retry Download…")) {
                        actions.prepareDownloads([clip])
                    }
                    .controlSize(.small)
                    .disabled(downloads.busy)
                    .accessibilityHint(clipNames[clip.id] ?? scene.title)
                }
            }
        }
        .frame(maxWidth: 180)
        .help(clipNames[clip.id] ?? scene.title)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(tr("Settings"))
                .font(.headline)
            VStack(spacing: 0) {
                settingsRow(tr("Automatically Switch Wallpaper"), icon: "clock") {
                    Toggle(tr("Automatically Switch Wallpaper"), isOn: Binding(get: { state.automatic }, set: { _ in actions.toggleAutomatic() }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                Divider()
                settingsRow(tr("Sync Screen Saver"), icon: "display") {
                    Toggle(tr("Sync Screen Saver"), isOn: Binding(get: { state.syncScreenSaver }, set: actions.setScreenSaverSync))
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                Divider()
                settingsRow(tr("Schedule"), detail: state.solarTimes, icon: "calendar") {
                    Picker(tr("Schedule"), selection: Binding(get: { state.scheduleMode }, set: actions.selectScheduleMode)) {
                        ForEach(ScheduleMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                    if state.scheduleMode == .custom, let selectedLocation {
                        Button(tr("Edit Times…")) {
                            model.editingSchedule = CustomScheduleDraft(location: selectedLocation, minutes: state.customMinutes)
                        }
                        .aerialButtonStyle()
                    }
                }
                if state.scheduleMode == .solar {
                    Divider()
                    settingsRow(tr("Location Services"), detail: state.location, icon: "location") {
                        if state.needsLocationSettings {
                            Button(tr("Open Location Settings"), action: actions.openLocationSettings)
                        } else if state.canRetryLocation {
                            Button(tr("Retry Location"), action: actions.retryLocation)
                                .disabled(state.locating)
                        }
                        if state.offersTimeZoneEstimate {
                            Button(tr(state.usingTimeZoneEstimate ? "Stop Using Estimate" : "Use Time Zone Estimate"),
                                   action: actions.toggleTimeZoneEstimate)
                        }
                    }
                }
                Divider()
                settingsRow(tr("Local Aerial Videos"), detail: videoStatus, icon: "film") {
                    Button(tr("Open Wallpaper Settings"), action: actions.openWallpaperSettings)
                        .aerialButtonStyle()
                }
                Divider()
                settingsRow(tr("Show in Dock"), icon: "dock.rectangle") {
                    Toggle(tr("Show in Dock"), isOn: Binding(get: { state.showInDock }, set: actions.setDockVisibility))
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                Divider()
                settingsRow(tr("Launch at Login"), icon: "power") {
                    if state.loginStatus == .requiresApproval {
                        Button(tr("Allow in System Settings…"), action: actions.toggleLogin)
                    } else {
                        Toggle(tr("Launch at Login"), isOn: Binding(get: { state.loginStatus == .enabled }, set: { _ in actions.toggleLogin() }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary, lineWidth: 1)
            }
        }
    }

    private var videoStatus: String {
        let total = selectedLocation?.scenes.count ?? 0
        return tr("%ld/%ld ready", state.readyVideos.count, total)
    }

    private func settingsRow<Controls: View>(_ title: String, detail: String? = nil, icon: String,
                                            @ViewBuilder controls: () -> Controls) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
            controls()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .frame(minHeight: 45)
    }
}

extension View {
    @ViewBuilder
    func aerialButtonStyle(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            self
        }
    }
}
