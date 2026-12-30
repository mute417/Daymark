import CloudKit
import SwiftData
import SwiftUI
import WidgetKit

private struct EditorRequest: Identifiable {
    let id = UUID()
    let event: CountdownEvent
    let isNew: Bool
    let wasShared: Bool

    init(_ event: CountdownEvent, isNew: Bool) {
        self.event = event
        self.isNew = isNew
        wasShared = event.isShared
    }
}

private struct Notice: Identifiable {
    let id = UUID()
    let title: String
    let body: String
}

struct DaymarkRoot: View {
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Query(sort: \CountdownEvent.targetDate) private var events: [CountdownEvent]
    @ObservedObject private var requests = OpenRequests.shared
    @AppStorage("daymark.alerts") private var alertsEnabled = true
    @State private var tab: DockTab = .home
    @State private var memories = false
    @State private var selectedID: UUID?
    @State private var visibility: NavigationSplitViewVisibility = .all
    @State private var unlockedIDs = Set<UUID>()
    @State private var authenticating = false
    @State private var editor: EditorRequest?
    @State private var location: String?
    @State private var notice: Notice?
    @State private var cloudSheet: CloudInvitation?
    @State private var afterSave: EditorRequest?
    @State private var preparingShare = false

    private var split: Bool {
        widthClass == .regular && (tab == .home || tab == .calendar) && !events.isEmpty
    }

    // Show a useful starting detail on a large display without pushing an
    // unsolicited detail screen when the window shrinks to one column.
    private var detailID: UUID? {
        guard split else { return nil }
        if let selectedID { return selectedID }
        let archive = tab == .home && memories
        let candidates = events.filter { $0.isArchived == archive && !$0.isPrivate }
        if archive {
            return candidates.max { ($0.archivedDate ?? $0.targetDate) < ($1.archivedDate ?? $1.targetDate) }?.id
        }
        if tab == .home, let hero = candidates.first(where: { $0.isPinned }) { return hero.id }
        return DaymarkStore.publicAgenda(candidates, at: Date()).first?.id ?? candidates.last?.id
    }

    var body: some View {
        navigation
            .overlay(alignment: .bottom) {
                FloatingDock(selected: tab, choose: choose, add: add)
            }
            .overlay {
                if preparingShare {
                    ProgressView("Contacting iCloud…")
                        .padding(22).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                }
                if phase != .active && !unlockedIDs.isEmpty {
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                }
            }
            .sheet(item: $editor, onDismiss: finishEditing) { request in
                EventEditorView(event: request.event, isNew: request.isNew) { event in
                    save(request)
                }
            }
            .sheet(item: $cloudSheet) { invitation in
                InvitationSheet(invitation: invitation, stopped: {
                    cloudSheet = nil
                    DaymarkSharing.detach(invitation.event)
                    _ = persist()
                }, failed: { error in
                    cloudSheet = nil
                    report(error, title: "Sharing failed")
                })
            }
            .alert(item: $notice) { message in
                Alert(title: Text(message.title), message: Text(message.body), dismissButton: .default(Text("OK")))
            }
            .confirmationDialog("Open in Maps", isPresented: Binding(
                get: { location != nil }, set: { if !$0 { location = nil } }
            ), titleVisibility: .visible, presenting: location) { place in
                ForEach(MapDestination.allCases, id: \.self) { service in
                    Button("View in \(service.rawValue)") { maps(service, place: place, directions: false) }
                    Button("Directions in \(service.rawValue)") { maps(service, place: place, directions: true) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text($0) }
            .onChange(of: phase, initial: true) { _, current in
                if current == .background { lock() }
                if current == .active { activate() }
            }
            .onChange(of: alertsEnabled) { _, enabled in refresh(requestPermission: enabled) }
            .onReceive(NotificationCenter.default.publisher(for: .daymarkEventsChanged)) { _ in
                refresh(requestPermission: true)
            }
            .onOpenURL { url in
                guard url.scheme == "daymark", url.host == "event" else { return }
                requests.eventID = UUID(uuidString: url.lastPathComponent)
            }
            .onChange(of: requests.eventID, initial: true) { _, _ in openRequestedEvent() }
            .onChange(of: requests.invitation, initial: true) { _, metadata in
                guard let metadata else { return }
                requests.invitation = nil
                accept(metadata)
            }
    }

    @ViewBuilder private var navigation: some View {
        if split {
            NavigationSplitView(columnVisibility: $visibility) {
                section
                    .navigationSplitViewColumnWidth(min: 300, ideal: 380, max: 560)
            } detail: {
                NavigationStack {
                    if let detailID {
                        detail(detailID)
                    } else {
                        ContentUnavailableView("Choose a countdown", systemImage: "rectangle.stack",
                                               description: Text("Open a card to see its time, location and memories."))
                    }
                }
            }
            .navigationSplitViewStyle(.balanced)
        } else {
            NavigationStack(path: Binding<[UUID]>(
                get: { selectedID.map { [$0] } ?? [] },
                set: { selectedID = $0.last }
            )) {
                section
                    .navigationDestination(for: UUID.self) { id in detail(id) }
            }
        }
    }

    @ViewBuilder private var section: some View {
        switch tab {
        case .home:
            HomeTimeline(events: events, unlockedIDs: unlockedIDs, highlightedID: detailID, memories: Binding(
                get: { memories }, set: { showingArchive in
                    memories = showingArchive
                    selectedID = nil
                }),
                         add: add, action: handle)
        case .calendar:
            CalendarAgendaView(events: events, unlockedIDs: unlockedIDs) { handle($0, .open) }
        case .imports:
            ImportHubView(unlockedIDs: unlockedIDs) { editor = EditorRequest($0, isNew: true) }
        case .settings:
            SettingsView(events: events, split: widthClass == .regular, lock: {
                lock()
                notice = Notice(title: "Private events locked", body: "Unlock each private countdown to view it again.")
            }, test: { test(nil) }, alertsEnabled: $alertsEnabled)
        }
    }

    @ViewBuilder private func detail(_ id: UUID) -> some View {
        if let event = events.first(where: { $0.id == id }) {
            if event.isPrivate && !unlockedIDs.contains(id) {
                Button("Unlock private countdown") { handle(event, .open) }
            } else {
                EventDetailView(event: event,
                                onEdit: { handle(event, .edit) },
                                onArchive: { handle(event, .archive) },
                                onDirections: { handle(event, .directions) },
                                onTest: { handle(event, .test) },
                                onShareCloud: { share(event) },
                                onDelete: { delete(event) })
                    .id(id)
                    .privacySensitive(event.isPrivate)
            }
        } else {
            ContentUnavailableView("Countdown unavailable", systemImage: "calendar.badge.exclamationmark")
        }
    }

    private func choose(_ destination: DockTab) {
        selectedID = nil
        visibility = .all
        tab = destination
    }

    private func add() {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        editor = EditorRequest(CountdownEvent(title: "", targetDate: tomorrow), isNew: true)
    }

    private func handle(_ event: CountdownEvent, _ action: EventAction) {
        if event.isPrivate && !unlockedIDs.contains(event.id) {
            guard !authenticating else { return }
            authenticating = true
            Task {
                defer { authenticating = false }
                do {
                    if try await DeviceLock.authenticate(), phase != .background {
                        unlockedIDs.insert(event.id)
                        handle(event, action)
                    }
                } catch { report(error, title: "Couldn’t unlock countdown") }
            }
            return
        }
        switch action {
        case .open: selectedID = event.id
        case .edit:
            if event.sharedOwner == nil { editor = EditorRequest(event, isNew: false) }
        case .pin:
            event.isPinned.toggle()
            enforceHero(event)
            _ = persist()
        case .archive:
            event.archivedDate = event.isArchived ? nil : event.occurrence(at: Date())
            event.isArchived.toggle()
            event.isPinned = false
            if persist() {
                choose(.home)
                memories = !event.isArchived
            }
        case .directions: location = event.location
        case .test: test(event)
        }
    }

    private func enforceHero(_ event: CountdownEvent) {
        if event.isArchived { event.isPinned = false }
        guard event.isPinned else { return }
        for other in events where other.id != event.id && other.isPinned { other.isPinned = false }
    }

    private func save(_ request: EditorRequest) {
        let event = request.event
        if request.isNew { context.insert(event) }
        enforceHero(event)
        if persist(refreshAfterSave: false) {
            if event.isPrivate { unlockedIDs.remove(event.id) }
            if request.isNew || event.isPrivate {
                choose(.home)
                memories = event.isArchived
            }
            afterSave = request
        }
    }

    // Wait for the editor to dismiss before presenting a permission prompt or
    // the native sharing sheet. A canceled draft never reaches this path.
    private func finishEditing() {
        guard let request = afterSave else { return }
        afterSave = nil
        let event = request.event
        refresh(requestPermission: event.notificationsEnabled)
        if event.isShared && event.sharedOwner == nil {
            if request.wasShared {
                Task {
                    do { try await DaymarkSharing.update(event) }
                    catch { report(error, title: "Saved locally. Open Manage Sharing to retry.") }
                }
            } else {
                share(event, firstTime: true)
            }
        }
    }

    private func delete(_ event: CountdownEvent) {
        guard !event.isShared else { return }
        choose(.home)
        unlockedIDs.remove(event.id)
        context.delete(event)
        _ = persist()
    }

    private func persist(refreshAfterSave: Bool = true) -> Bool {
        do {
            try context.save()
            if refreshAfterSave { refresh(requestPermission: false) }
            return true
        } catch {
            context.rollback()
            report(error, title: "Couldn’t save countdown")
            return false
        }
    }

    private func lock() {
        unlockedIDs.removeAll()
        if editor?.event.isPrivate == true { editor = nil }
        if events.contains(where: { $0.id == selectedID && $0.isPrivate }) {
            selectedID = nil
        }
        location = nil
    }

    private func refresh(requestPermission: Bool) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-daymarkUITest") { return }
        #endif
        WidgetCenter.shared.reloadAllTimelines()
        Task {
            do {
                // Fetch the committed state. @Query can lag an insertion or deletion by a render.
                let items = try context.fetch(FetchDescriptor<CountdownEvent>(sortBy: [SortDescriptor(\.targetDate)]))
                try await DaymarkAlerts.shared.refresh(events: items, enabled: alertsEnabled,
                                                       requestPermission: requestPermission)
            } catch { report(error, title: "Couldn’t update reminders") }
        }
    }

    private func test(_ event: CountdownEvent?) {
        guard alertsEnabled else {
            notice = Notice(title: "Alerts are turned off", body: "Enable Local Alerts in Daymark Settings first.")
            return
        }
        Task {
            do { try await DaymarkAlerts.shared.test(event: event) }
            catch { report(error, title: "Couldn’t send alert") }
        }
    }

    private func maps(_ destination: MapDestination, place: String, directions: Bool) {
        guard let url = destination.url(for: place, directions: directions) else { return }
        openURL(url) { success in
            if !success { notice = Notice(title: "Couldn’t open Maps", body: "Check your connection and try again.") }
        }
    }

    private func activate() {
        openRequestedEvent()
        refresh(requestPermission: false)
        guard events.contains(where: { $0.sharedOwner != nil }) else { return }
        Task {
            do {
                try await DaymarkSharing.refresh(events, context: context)
                refresh(requestPermission: false)
            } catch {
                // Retain the local copy while offline. Manage Sharing can retry.
                if (error as? CKError)?.code != .networkUnavailable {
                    report(error, title: "Couldn’t refresh shared countdowns")
                }
            }
        }
    }

    private func openRequestedEvent() {
        guard phase == .active, let id = requests.eventID else { return }
        requests.eventID = nil
        if let event = events.first(where: { $0.id == id }) {
            choose(.home)
            memories = event.isArchived
            handle(event, .open)
        }
    }

    private func share(_ event: CountdownEvent, firstTime: Bool = false) {
        guard !preparingShare, event.isShared, !event.isPrivate else { return }
        preparingShare = true
        Task {
            defer { preparingShare = false }
            do { cloudSheet = try await DaymarkSharing.prepare(event) }
            catch {
                if firstTime {
                    DaymarkSharing.detach(event)
                    _ = persist()
                }
                report(error, title: "Couldn’t open iCloud sharing")
            }
        }
    }

    private func accept(_ metadata: CKShare.Metadata) {
        Task {
            do {
                let event = try await DaymarkSharing.accept(metadata, context: context)
                refresh(requestPermission: false)
                choose(.home)
                memories = event.isArchived
                selectedID = event.id
            } catch { report(error, title: "Couldn’t open invitation") }
        }
    }

    private func report(_ error: Error, title: String) {
        notice = Notice(title: title, body: error.localizedDescription)
    }
}
