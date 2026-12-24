import SwiftUI
import LanguageCore
import UserNotifications

/// Settings (HANDOFF.md 3.8).
struct SettingsView: View {
    /// As a tab's first page, which draws its own title.
    var isTab = false
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @State private var iCloudStatus = "Checking…"

    var body: some View {
        @Bindable var prefs = prefs
        let list = PlainList {
            if isTab { PageTitle("Settings").listRowSeparator(.hidden) }
            if model.languages.count > 1 {
                LabeledSection("Language") {
                    Picker(selection: Binding(get: { model.language }, set: { model.activate($0) })) {
                        ForEach(model.languages) { Text($0.name).tag($0) }
                    } label: {
                        label("Learning")
                    }
                }
            }
            LabeledSection("Sync") {
                value("iCloud", iCloudStatus)
            }
            LabeledSection("Offline") {
                value("Dictionary", model.hasDictionary ? "Built in (\(model.contentVersion))" : "Missing")
                value("Texts on this device", "\(model.library.entries.count)")
                value("\(model.language.name) voice", SpeechPlayer.hasEnhancedVoice(for: model.language) ? "Enhanced" : "Standard only")
            }
            Section {
                NavigationLink(value: Route.whatsNew) { label("What's new in the library") }
            }
            LabeledSection("Reading") {
                Picker(selection: $prefs.level) {
                    ForEach(["A1", "A2", "B1", "B2"], id: \.self) { Text($0).tag($0) }
                } label: {
                    label("Level")
                }
                Picker(selection: $prefs.textScale) {
                    Text("Small").tag(0.85)
                    Text("Default").tag(1.0)
                    Text("Large").tag(1.15)
                    Text("Larger").tag(1.3)
                    Text("Largest").tag(1.5)
                } label: {
                    label("Text size")
                }
                Toggle(isOn: $prefs.translationInHelp) { label("Sentence translation in help") }.tint(Theme.toggleOn)
            }
            Section {
                Stepper(value: $prefs.newItemsPerDay, in: 0...50) { label("New items per day: \(prefs.newItemsPerDay)") }
                Toggle(isOn: $prefs.reminderEnabled) { label("Daily reminder") }.tint(Theme.toggleOn)
                if prefs.reminderEnabled {
                    DatePicker(selection: reminderTime, displayedComponents: .hourAndMinute) { label("Time") }
                }
            } header: {
                SectionTitle("Remember").textCase(nil)
            }
            LabeledSection("Acknowledgements") {
                Text("Dictionary entries and inflections from Wiktionary (via kaikki.org), CC BY-SA 4.0.")
                Text("Inflected forms from Morph-it!, CC BY-SA 2.0.")
                Text("Example sentences from Tatoeba, CC BY 2.0 FR.")
                Text("Word frequencies from FrequencyWords (OpenSubtitles 2018), CC BY-SA 4.0.")
                Text("Fonts: Young Serif and Figtree, SIL Open Font License 1.1.")
                Text("Reading texts are drafted with the help of AI. Texts marked Draft have not yet been reviewed by a native speaker.")
            }
            .font(.ui(.footnote))
            Section {
                value("Version", version)
            }
        }
        .formStyle(.grouped)
        .task { await checkICloud() }
        .onChange(of: prefs.reminderEnabled) { _, on in Task { await Reminder.update(enabled: on, minutes: prefs.reminderMinutes) } }
        .onChange(of: prefs.reminderMinutes) { _, m in Task { await Reminder.update(enabled: prefs.reminderEnabled, minutes: m) } }
        if isTab { list.ownTitle(Text("Settings")) } else { list.navigationTitle("Settings") }
    }

    /// A row's name. On the Mac, the list's font doesn't reach the label of a control or a link.
    private func label(_ name: String) -> Text { Text(name).font(.ui(.body)) }

    private func value(_ name: String, _ value: String) -> some View {
        LabeledContent { Text(value).foregroundStyle(Theme.secondary) } label: { label(name) }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(prefs.reminderMinutes * 60))
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            prefs.reminderMinutes = (c.hour ?? 19) * 60 + (c.minute ?? 0)
        }
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    private func checkICloud() async {
        guard FileManager.default.ubiquityIdentityToken != nil else {
            iCloudStatus = "Signed out: progress stays on this device"
            return
        }
        iCloudStatus = "On"
    }
}

/// The daily Remember reminder: one repeating local notification.
enum Reminder {
    static let id = "remember-daily"

    @MainActor static func update(enabled: Bool, minutes: Int) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard enabled else { return }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = "Time for Remember"
        content.body = "A few cards are waiting, with the sentences they came from."
        var when = DateComponents()
        when.hour = minutes / 60
        when.minute = minutes % 60
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true))
        try? await center.add(request)
    }
}
