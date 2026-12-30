import SwiftUI
import WidgetKit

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
    let split: Bool
    let lock: () -> Void
    let test: () -> Void
    @Binding var alertsEnabled: Bool
    @AppStorage("daymark.themeMode") private var theme: ThemeMode = .system
    @State private var widgets: [String] = []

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
            Section("Siri & Smart Auto-Widget") {
                TimelineView(.periodic(from: .now, by: 60)) { tick in
                    if let event = DaymarkStore.publicAgenda(events, at: tick.date).first {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(event.title).font(.headline)
                                Text(EventReading(event, at: tick.date).date)
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: event.motif) }
                    } else {
                        Text("No upcoming public events").foregroundStyle(.secondary)
                    }
                }
                Text("Ask Siri “What’s next in Daymark?”")
                LabeledContent("Active widgets", value: widgets.isEmpty ? "None" : widgets.joined(separator: ", "))
                if DaymarkStore.hasSharedContainer {
                    Text("Add Daymark to your Home or Lock Screen. The small widget also fits StandBy and compatible CarPlay displays.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Label("This build uses local storage. Widgets need an App Group.", systemImage: "info.circle")
                        .font(.footnote)
                }
            }
            Section("Notifications") {
                Toggle("Local Alerts", isOn: $alertsEnabled)
                Button("Send Test Notification", action: test).disabled(!alertsEnabled)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Open System Settings", destination: url)
                }
            }
            Section {
                Button(action: lock) {
                    Label("Lock All Private Events", systemImage: "lock.fill")
                }
            } header: { Text("Privacy") } footer: {
                Text("Private events lock when Daymark goes into the background. They never appear in Siri or widgets.")
            }
            Section("Display") {
                LabeledContent("Navigation", value: split ? "Side by side" : "Single column")
                LabeledContent("Grid", value: "Two equal columns")
                Text("Daymark follows the available window size when you rotate, resize, or unfold your device.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .contentMargins(.bottom, 86, for: .scrollContent)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            WidgetCenter.shared.getCurrentConfigurations { result in
                guard case let .success(configurations) = result else { return }
                let names = configurations.filter { $0.kind == "Daymark" }.map { info -> String in
                    switch info.family {
                    case .accessoryInline, .accessoryCircular, .accessoryRectangular: return "Lock Screen"
                    case .systemSmall: return "Small"
                    case .systemMedium: return "Medium"
                    case .systemLarge: return "Large"
                    default: return "Extra large"
                    }
                }
                Task { @MainActor in widgets = Set(names).sorted() }
            }
        }
    }
}
