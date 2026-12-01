import SwiftUI

final class CustomScheduleDraft: ObservableObject, Identifiable {
    let location: AerialLocation
    @Published var included: Set<Scene>
    @Published var minutes: [Scene: Int]

    var id: String { location.id }

    init(location: AerialLocation, minutes: [Scene: Int]) {
        self.location = location
        included = Set(minutes.keys)
        self.minutes = CustomSchedule.defaults(for: location.scenes).merging(minutes) { _, saved in saved }
    }
}

struct CustomScheduleEditor: View {
    @ObservedObject var draft: CustomScheduleDraft
    let save: ([Scene: Int]) -> Void
    let dismiss: () -> Void

    private static let referenceDay = Date(timeIntervalSince1970: 0)
    private static let utc = TimeZone(secondsFromGMT: 0)!
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }

    private var selectedMinutes: [Scene: Int] { draft.minutes.filter { draft.included.contains($0.key) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(draft.location.title).font(.title2.weight(.semibold))
                Text(tr("Set a start time for each scene. Uncheck a scene to skip it."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(draft.location.scenes, id: \.self) { scene in
                    if scene != draft.location.scenes.first { Divider() }
                    HStack {
                        Toggle(scene.title, isOn: Binding(
                            get: { draft.included.contains(scene) },
                            set: { on in
                                if on { draft.included.insert(scene) } else { draft.included.remove(scene) }
                            }
                        ))
                        .toggleStyle(.checkbox)
                        Spacer()
                        DatePicker(tr("%@ start time", scene.title), selection: time(for: scene), displayedComponents: .hourAndMinute)
                            .datePickerStyle(.stepperField)
                            .labelsHidden()
                            .disabled(!draft.included.contains(scene))
                            .environment(\.timeZone, Self.utc)
                            .environment(\.calendar, Self.calendar)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            if CustomSchedule(minutes: selectedMinutes) == nil {
                Text(tr(draft.included.isEmpty ? "Select at least one scene." : "Give each selected scene a different time."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(tr("Cancel")) { dismiss() }
                    .aerialButtonStyle()
                    .keyboardShortcut(.cancelAction)
                Button(tr("Save")) {
                    save(selectedMinutes)
                    dismiss()
                }
                .aerialButtonStyle(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(CustomSchedule(minutes: selectedMinutes) == nil)
            }
        }
        .padding(22)
        .frame(width: 390)
    }

    private func time(for scene: Scene) -> Binding<Date> {
        Binding(
            get: { Self.referenceDay.addingTimeInterval(Double(draft.minutes[scene, default: 0] * 60)) },
            set: {
                let time = Self.calendar.dateComponents([.hour, .minute], from: $0)
                draft.minutes[scene] = (time.hour ?? 0) * 60 + (time.minute ?? 0)
            }
        )
    }
}
