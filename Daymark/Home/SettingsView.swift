import SwiftUI
import WidgetKit
import UniformTypeIdentifiers

enum ThemeMode: String, CaseIterable {
    case system = "System", light = "Light", dark = "Dark"
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsView: View {
    let events: [CountdownEvent]
    @Binding var alertsEnabled: Bool
    let share: (CountdownEvent) -> Void
    @EnvironmentObject private var access: DaymarkAccess
    @AppStorage("daymark.themeMode") private var theme: ThemeMode = .system
    @AppStorage("daymark.previews") private var previews = true
    @State private var checkWidget = false

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $theme) {
                    ForEach(ThemeMode.allCases, id: \.self) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Toggle(isOn: Binding(get: { access.session.enabled }, set: access.setEnabled)) {
                    Label("Lock with \(DeviceLock.methodName)",
                          systemImage: DeviceLock.methodName == "Face ID" ? "faceid" : "lock.fill")
                }
                .accessibilityIdentifier("settings.lock")
                .disabled(access.session.attempt != nil)
                if let error = access.error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            } header: { Text("Privacy") } footer: {
                Text("Unlock at launch and after locking your device. Switching apps keeps Daymark unlocked. Reminder titles are hidden while app lock is enabled.")
            }
            Section {
                Toggle(isOn: $previews) {
                    Label("Show in Widgets & Siri", systemImage: "rectangle.3.group.fill")
                }
                NavigationLink {
                    WidgetCopySettings(events: events)
                } label: {
                    Label("Copy for Widget", systemImage: "doc.on.doc")
                }
                .accessibilityIdentifier("settings.widget")
                Button {
                    NotificationCenter.default.post(name: .daymarkRefreshWidgets, object: nil)
                    checkWidget = true
                } label: {
                    Label("Refresh Widgets", systemImage: "arrow.clockwise")
                }
                .alert(DaymarkStore.hasSharedContainer ? "Refresh requested" : "Automatic widgets unavailable",
                       isPresented: $checkWidget) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(DaymarkStore.hasSharedContainer
                         ? "WidgetKit will update your widgets. Check that Show in Widgets & Siri is on."
                         : "Choose Copy for Widget, then paste the countdown into Edit Widget. Automatic sync requires the same App Group (\(DaymarkStore.groupID)) in the app and widget.")
                }
            } header: { Text("Widgets & Siri") } footer: {
                Text("Show your next countdown outside the app, even when Daymark is locked.")
            }
            Section("Sharing") {
                NavigationLink {
                    CloudSharingSettings(events: events, share: share)
                } label: {
                    Label("Share with iCloud", systemImage: "icloud.fill")
                }
                .accessibilityIdentifier("settings.icloud")
            }
            Section("Notifications") {
                Toggle(isOn: $alertsEnabled) { Label("Local Alerts", systemImage: "bell.fill") }
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Open System Settings", destination: url)
                }
            }
        }
        .contentMargins(.bottom, 86, for: .scrollContent)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CloudSharingSettings: View {
    let events: [CountdownEvent]
    let share: (CountdownEvent) -> Void
    @State private var choice: CountdownEvent?

    var body: some View {
        let eligible = events.filter { !$0.isPrivate && (!$0.isMemory(at: .now) || $0.isShared) }
        List {
            Section {
                if eligible.isEmpty { Text("Add a countdown to invite someone.").foregroundStyle(.secondary) }
                ForEach(eligible) { event in
                    Button {
                        if event.isShared { share(event) } else { choice = event }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: event.isShared ? "person.2.fill" : "person.badge.plus")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(event.title).font(.headline).foregroundStyle(.primary)
                                Text(event.isShared ? "Manage sharing" : "Invite viewers")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } footer: {
                Text("Only invited people can view a shared countdown. Your notes, photos, videos, memories and reminders stay private.")
            }
        }
        .contentMargins(.bottom, 86, for: .scrollContent)
        .navigationTitle("Share with iCloud")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Share this countdown?", isPresented: Binding(
            get: { choice != nil }, set: { if !$0 { choice = nil } }
        ), presenting: choice) { item in
            Button("Choose People") { share(item) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("People you invite can see “\(item.title)”, its short label, schedule, time zone, calendar and location including the exact pin.")
        }
    }
}

private struct WidgetCopySettings: View {
    let events: [CountdownEvent]
    @State private var copied: UUID?

    var body: some View {
        List {
            Section {
                let available = events.filter { !$0.isPrivate && !$0.isMemory(at: .now) }
                if available.isEmpty { Text("Add a countdown first.").foregroundStyle(.secondary) }
                ForEach(available) { event in
                    Button {
                        guard let text = WidgetSelection.text(for: event) else { return }
                        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: [
                            .localOnly: true, .expirationDate: Date().addingTimeInterval(600)
                        ])
                        copied = event.id
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(event.title).font(.headline).foregroundStyle(.primary)
                                Text(event.shortDate(at: .now, template: "yMMMd")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Label(copied == event.id ? "Copied" : "Copy",
                                  systemImage: copied == event.id ? "checkmark" : "doc.on.doc")
                        }
                    }
                }
            } header: { Text("Choose a countdown") } footer: {
                Text("The clipboard copy expires after 10 minutes. It contains the title, schedule and time zone. Notes, photos and locations are excluded.")
            }
            Section("Set up without an App Group") {
                Text("1. Add the Daymark Countdown widget to your Home Screen.")
                Text("2. Touch and hold the widget, choose Edit Widget, then paste into Countdown.")
                Text("3. The widget counts down independently. Copy again after changing an event.")
                Text("If Daymark isn’t in the widget gallery, check that your signer kept DaymarkWidgetExtension. App-only installations can’t display widgets.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .contentMargins(.bottom, 86, for: .scrollContent)
        .navigationTitle("Copy for Widget")
        .navigationBarTitleDisplayMode(.inline)
    }
}
