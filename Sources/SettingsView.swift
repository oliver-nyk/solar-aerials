import ServiceManagement
import SwiftUI

struct SettingsSnapshot: Equatable {
    var locationID = ""
    var automatic = false
    var scheduleMode: ScheduleMode = .solar
    var customMinutes: [Scene: Int] = [:]
    var loginStatus: SMAppService.Status = .notRegistered
    var scene: Scene?
    var nextScene: String?
    var times: [Scene: String] = [:]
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
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    let actions: SettingsActions

    private var state: SettingsSnapshot { model.snapshot }
    private var locations: [AerialLocation] { model.catalog.locations }
    private var thumbnails: [String: NSImage] { model.catalog.thumbnails }
    private var clipNames: [String: String] { model.catalog.clipNames }
    private var selectedLocation: AerialLocation? { locations.first { $0.id == state.locationID } }

    var body: some View {
        ScrollView { content }
            .frame(minWidth: 590, idealWidth: 720, minHeight: 520, idealHeight: 650)
            .background(Color(nsColor: .windowBackgroundColor))
            .sheet(item: $model.editingSchedule) { draft in
                CustomScheduleEditor(draft: draft, save: { actions.saveCustomSchedule($0, draft.location.id) },
                                     dismiss: { model.editingSchedule = nil })
            }
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 22) {
            overview
            scenes
            settings
        }
        .frame(maxWidth: 800)
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    private var overview: some View {
        HStack(spacing: 16) {
            Image(systemName: state.scene?.symbol ?? "sun.horizon")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.orange)
                .frame(width: 54, height: 54)
                .background(.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 16))
                .accessibilityHidden(true)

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
                .buttonStyle(.borderedProminent)
                .disabled(state.scene == nil || state.scene.map { !state.readyVideos.contains($0) } == true)
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15).strokeBorder(.quaternary, lineWidth: 1)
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
                let scheduledScenes = selectedLocation.scenes.filter {
                    state.scheduleMode == .solar || state.customMinutes[$0] != nil
                }
                HStack(alignment: .top, spacing: 10) {
                    ForEach(scheduledScenes, id: \.self) { scene in
                        if let clip = selectedLocation.clips[scene] {
                            sceneCard(scene, clip: clip)
                        }
                    }
                    if scheduledScenes.count < 4 { Spacer(minLength: 0) }
                }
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
                if !state.readyVideos.contains(scene) {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(tr("Video not downloaded"))
                }
                Spacer(minLength: 4)
                Text(state.times[scene] ?? "—")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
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
                settingsRow(tr("Schedule"), icon: "calendar") {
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
