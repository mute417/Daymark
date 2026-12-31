import CloudKit
import SwiftData
import SwiftUI
import WidgetKit

private struct EditorRequest: Identifiable {
    let id = UUID()
    let event: CountdownEvent
    let isNew: Bool

    init(_ event: CountdownEvent, isNew: Bool) {
        self.event = event
        self.isNew = isNew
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
    @AppStorage("daymark.previews") private var previews = true
    @State private var tab: DockTab = .home
    @State private var memories = false
    @State private var selectedID: UUID?
    @State private var visibility: NavigationSplitViewVisibility = .all
    @EnvironmentObject private var access: DaymarkAccess
    @State private var editor: EditorRequest?
    @State private var location: EventPlace?
    @State private var mapMode: MapMode = .both
    @State private var currentTime = Date()
    private enum MapMode { case view, directions, both }
    @State private var notice: Notice?
    @State private var cloudSheet: CloudInvitation?
    @State private var deleteAfterDismiss: UUID?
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
        let candidates = events.filter { $0.isMemory(at: currentTime) == archive }
        if archive {
            return candidates.max { ($0.archivedDate ?? $0.targetDate) < ($1.archivedDate ?? $1.targetDate) }?.id
        }
        if tab == .home, let banner = candidates.first(where: { $0.isPinned }) { return banner.id }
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
            }
            .sheet(item: $editor, onDismiss: finishEditing) { request in
                EventEditorView(event: request.event, isNew: request.isNew,
                                onSave: { _ in save(request) },
                                onDelete: { deleteAfterDismiss = request.event.id })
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
                    if mapMode != .directions {
                        Button("View in \(service.rawValue)") { maps(service, place: place, directions: false) }
                    }
                    if mapMode != .view {
                        Button("Directions in \(service.rawValue)") { maps(service, place: place, directions: true) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text($0.name) }
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now in
                if phase == .active { currentTime = now }
            }
            .onChange(of: phase, initial: true) { _, current in
                if current == .active { currentTime = Date(); activate() }
            }
            .onChange(of: access.session.enabled) { _, _ in refresh(requestPermission: false) }
            .onChange(of: alertsEnabled) { _, enabled in refresh(requestPermission: enabled) }
            .onChange(of: previews) { _, _ in refreshWidgets() }
            .onReceive(NotificationCenter.default.publisher(for: .daymarkRefreshWidgets)) { _ in refreshWidgets() }
            .onReceive(NotificationCenter.default.publisher(for: .daymarkEventsChanged)) { _ in
                refresh(requestPermission: true)
            }
            .onChange(of: requests.eventID, initial: true) { _, _ in openRequestedEvent() }
            .onChange(of: requests.notesBatch?.id, initial: true) { _, id in
                if id != nil && editor == nil { choose(.imports) }
            }
            .onChange(of: requests.importID) { _, _ in openInboxIfNeeded() }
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
            HomeTimeline(events: events, highlightedID: detailID, memories: Binding(
                get: { memories }, set: { showingArchive in
                    memories = showingArchive
                    selectedID = nil
                }),
                         add: add, action: handle)
        case .calendar:
            CalendarAgendaView(events: events) { handle($0, .open) }
        case .imports:
            ImportHubView() { editor = EditorRequest($0, isNew: true) }
        case .settings:
            SettingsView(events: events, alertsEnabled: $alertsEnabled) { event in
                share(event)
            }
        }
    }

    @ViewBuilder private func detail(_ id: UUID) -> some View {
        if let event = events.first(where: { $0.id == id }) {
            EventDetailView(event: event,
                            onEdit: { handle(event, .edit) },
                            onViewMap: { mapMode = .view; location = event.place },
                            onDirections: { mapMode = .directions; location = event.place })
                .id(id)
                .privacySensitive(access.session.enabled || event.isPrivate)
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
        switch action {
        case .open: selectedID = event.id
        case .edit:
            if event.sharedOwner == nil { editor = EditorRequest(event, isNew: false) }
        case .pin:
            event.isPinned.toggle()
            enforceBanner(event)
            _ = persist()
        case .directions:
            mapMode = .both
            location = event.place
        }
    }

    private func enforceBanner(_ event: CountdownEvent) {
        if event.isMemory(at: .now) { event.isPinned = false }
        guard event.isPinned else { return }
        for other in events where other.id != event.id && other.isPinned { other.isPinned = false }
    }

    private func save(_ request: EditorRequest) {
        let event = request.event
        if request.isNew { context.insert(event) }
        enforceBanner(event)
        if persist(refreshAfterSave: false) {
            if request.isNew || (tab == .home && memories != event.isMemory(at: .now)) {
                choose(.home)
                memories = event.isMemory(at: .now)
            }
            afterSave = request
        }
    }

    // Wait for the editor to dismiss before presenting a permission prompt or
    // the native sharing sheet. A canceled draft never reaches this path.
    private func finishEditing() {
        if let id = deleteAfterDismiss {
            deleteAfterDismiss = nil
            if let event = events.first(where: { $0.id == id }) { delete(event) }
            return
        }
        guard let request = afterSave else { return }
        afterSave = nil
        let event = request.event
        refresh(requestPermission: event.notificationsEnabled)
        if event.isShared && event.sharedOwner == nil {
            Task {
                do { try await DaymarkSharing.update(event) }
                catch { report(error, title: "Saved locally. Open iCloud Sharing in Settings to retry.") }
            }
        }
    }

    private func delete(_ event: CountdownEvent) {
        guard !event.isShared else { return }
        choose(.home)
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

    private func refreshWidgets() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-daymarkUITest") { return }
        #endif
        do {
            let items = previews ? try context.fetch(FetchDescriptor<CountdownEvent>(
                sortBy: [SortDescriptor(\.targetDate)])) : []
            try WidgetFeed.publish(items, enabled: previews)
            WidgetCenter.shared.reloadAllTimelines()
        } catch { report(error, title: "Couldn’t refresh widgets") }
    }

    private func refresh(requestPermission: Bool) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-daymarkUITest") { return }
        #endif
        refreshWidgets()
        Task {
            do {
                // Fetch the committed state. @Query can lag an insertion or deletion by a render.
                let items = try context.fetch(FetchDescriptor<CountdownEvent>(sortBy: [SortDescriptor(\.targetDate)]))
                try await DaymarkAlerts.shared.refresh(events: items, enabled: alertsEnabled,
                                                       requestPermission: requestPermission)
            } catch { report(error, title: "Couldn’t update reminders") }
        }
    }

    private func maps(_ destination: MapDestination, place: EventPlace, directions: Bool) {
        guard let url = destination.url(for: place, directions: directions) else { return }
        openURL(url) { success in
            if !success { notice = Notice(title: "Couldn’t open Maps", body: "Check your connection and try again.") }
        }
    }

    private func activate() {
        if requests.eventID == nil && requests.invitation == nil { openInboxIfNeeded() }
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

    private func openInboxIfNeeded() {
        guard phase == .active, editor == nil, selectedID == nil || requests.importID != nil,
              let latest = try? ImportInbox.app.items().first else { return }
        let seen = UserDefaults.standard.string(forKey: "daymark.latestImport")
        guard requests.importID != nil || latest.id.uuidString != seen else { return }
        requests.importID = nil
        choose(.imports)
    }

    private func openRequestedEvent() {
        guard phase == .active, let id = requests.eventID else { return }
        requests.eventID = nil
        if let event = events.first(where: { $0.id == id }) {
            choose(.home)
            memories = event.isMemory(at: .now)
            handle(event, .open)
        }
    }

    private func share(_ event: CountdownEvent) {
        guard !preparingShare, !event.isPrivate else { return }
        let firstTime = !event.isShared
        event.isShared = true
        preparingShare = true
        Task {
            defer { preparingShare = false }
            do {
                cloudSheet = try await DaymarkSharing.prepare(event)
                _ = persist()
            }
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
                memories = event.isMemory(at: .now)
                selectedID = event.id
            } catch { report(error, title: "Couldn’t open invitation") }
        }
    }

    private func report(_ error: Error, title: String) {
        notice = Notice(title: title, body: error.localizedDescription)
    }
}
