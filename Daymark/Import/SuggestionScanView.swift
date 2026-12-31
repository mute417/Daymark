import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SuggestionScanView<OtherSources: View>: View {
    let mail: Bool
    let select: (ImportedDate) -> Void
    @ViewBuilder let otherSources: () -> OtherSources
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @Query private var events: [CountdownEvent]
    @ObservedObject private var requests = OpenRequests.shared
    @State private var provider: MailProvider = .iCloud
    @State private var address = ""
    @State private var password = ""
    @State private var report: MailReadReport?
    @State private var task: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var progressText = ""
    @State private var pickFolder = false
    @State private var search = ""
    @AppStorage("daymark.notesSetupComplete") private var notesConfigured = false
    @State private var setupExpanded = false
    @FocusState private var editing: Bool

    var body: some View {
        Form {
            if task != nil {
                Section {
                    ProgressView(progressText)
                    Button("Stop Scan", role: .cancel) { cancel() }
                }
            } else if let report {
                review(report)
            } else {
                if mail { mailForm } else { notesForm }
                if let errorMessage {
                    Section { Text(errorMessage).font(.subheadline).foregroundStyle(.red) }
                }
                Section("Other sources") {
                    Button { pickFolder = true } label: {
                        Label("Scan a Folder in Files", systemImage: "folder")
                    }
                    NavigationLink {
                        otherSources()
                            .navigationTitle(mail ? "Import Message" : "Notes & Reminders")
                    } label: {
                        Label(mail ? "Paste or Open One Message" : "Paste, Open a Note or Use Reminders",
                              systemImage: mail ? "envelope" : "checklist")
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { result in
            do {
                let url = try result.get()
                start { progress in try await DateRecommendations.scanFolder(url, progress: progress) }
            } catch { errorMessage = error.localizedDescription }
        }
        .onChange(of: requests.notesBatch?.id, initial: true) { _, _ in
            guard !mail, let batch = requests.notesBatch else { return }
            notesConfigured = true
            requests.notesBatch = nil
            start { progress in try await DateRecommendations.scan(batch.texts, progress: progress) }
        }
        .onChange(of: phase) { _, current in
            if current == .background { password = "" }
        }
        .onAppear { if !notesConfigured { setupExpanded = true } }
        .onDisappear { cancel(); password = "" }
    }

    private var mailForm: some View {
        Group {
            Section {
                Picker("Mail account", selection: $provider) {
                    ForEach(MailProvider.allCases) { source in Text(source.rawValue).tag(source) }
                }
                .onChange(of: provider) { _, _ in password = ""; address = ""; errorMessage = nil }
                TextField("Email address", text: $address)
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().focused($editing)
                SecureField("App password", text: $password)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().focused($editing)
                Link("Get an app password from \(provider.rawValue)", destination: provider.help)
                    .font(.subheadline)
            } header: { Text("Connect for this scan") } footer: {
                Text("Choose the provider behind your mail app. Use a separate app password, never your regular password. Daymark connects directly to \(provider.host) and doesn’t save your credentials.")
            }
            Section {
                Button {
                    let user = address.trimmingCharacters(in: .whitespacesAndNewlines)
                    var secret = password.trimmingCharacters(in: .whitespacesAndNewlines)
                    if provider == .gmail { secret = secret.replacingOccurrences(of: " ", with: "") }
                    password = ""
                    let reader = MailboxReader(provider: provider)
                    start { progress in try await reader.scan(address: user, password: secret, progress: progress) }
                } label: {
                    Label("Scan Mail for Dates", systemImage: "envelope.badge")
                }
                .accessibilityIdentifier("scan.mail")
                .disabled(!address.contains("@") || password.isEmpty)
            } footer: {
                Text("Scan every message in All Mail or your readable mail folders. Daymark checks up to the first 128 KB per message for upcoming dates, without marking it read. Large mailboxes can take time. Keep Daymark open.")
            }
        }
    }

    private var notesForm: some View {
        Section {
            Button {
                if let url = URL(string: "shortcuts://run-shortcut?name=Daymark%20Notes") {
                    openURL(url) { opened in
                        if !opened { setupExpanded = true }
                    }
                }
            } label: { Label("Scan Apple Notes", systemImage: "note.text") }
            .accessibilityIdentifier("scan.notes")
            DisclosureGroup("Set up once in Shortcuts", isExpanded: $setupExpanded) {
                Text("1. Create a shortcut named Daymark Notes.")
                Text("2. Add Find Notes. Leave filters and Limit off to include every note available to Shortcuts.")
                Text("3. Add Scan Notes in Daymark. Set Note bodies to the Notes result, then tap that variable and choose Body.")
                Text("4. Run the shortcut and allow access. Return here to review the dates.")
                if let url = URL(string: "shortcuts://create-shortcut") {
                    Link("Create Shortcut", destination: url)
                }
            }
        } footer: {
            Text("Apple Notes shares its text through Shortcuts. Daymark scans the notes you authorize on this device and suggests dates for review. Locked notes may be unavailable.")
        }
    }

    @ViewBuilder private func review(_ report: MailReadReport) -> some View {
        let existing = Set(events.map {
            DateRecommendations.key($0.title, at: $0.targetDate, allDay: $0.allDay, zone: $0.eventCalendar.timeZone)
        })
        let candidates = report.suggestions.filter {
            !existing.contains(DateRecommendations.key($0.title, at: $0.date, allDay: $0.allDay, zone: $0.zone))
        }
        Section {
            LabeledContent("Items scanned", value: report.messages.formatted())
            LabeledContent("New dates", value: candidates.count.formatted())
            if report.unreadableFolders > 0 { Text("Skipped \(report.unreadableFolders) unreadable folders or files.") }
            Button("New Scan") { self.report = nil; search = "" }
        }
        if candidates.isEmpty {
            Text("No new upcoming dates found.").foregroundStyle(.secondary)
        } else {
            Section("Suggested countdowns") {
                if candidates.count > 6 { TextField("Filter by title", text: $search) }
                ForEach(candidates.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }) { item in
                    Button { select(item) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "calendar.badge.plus").foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                                Text(item.date, format: Date.FormatStyle(
                                    date: .abbreviated, time: item.allDay ? .omitted : .shortened, timeZone: item.zone
                                )).font(.subheadline).foregroundStyle(.secondary)
                                if !item.notes.isEmpty { Text(item.notes).lineLimit(2).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private typealias ProgressHandler = @Sendable (Int, Int) async -> Void

    private func start(_ scan: @escaping (@escaping ProgressHandler) async throws -> MailReadReport) {
        cancel()
        editing = false
        errorMessage = nil
        report = nil
        progressText = "Preparing scan…"
        task = Task {
            do {
                let result = try await scan { checked, found in
                    guard !Task.isCancelled else { return }
                    await MainActor.run { progressText = "\(checked) scanned · \(found) dates" }
                }
                try Task.checkCancellation()
                report = result
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
            if !Task.isCancelled { task = nil }
        }
    }

    private func cancel() {
        task?.cancel()
        task = nil
    }
}
