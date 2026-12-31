import CloudKit
import CoreLocation
import SwiftData
import SwiftUI

/// Keep the local SwiftData store separate from the small, opt-in record
/// that can be shared with invited participants. No private content, photos,
/// notes, notification preferences or memories cross this boundary.
@MainActor
enum DaymarkSharing {
    private static let zoneName = "DaymarkShares"
    private static let recordType = "SharedCountdown"

    enum Failure: LocalizedError {
        case unavailable, invalidShare, privateEvent

        var errorDescription: String? {
            switch self {
            case .unavailable: "Sharing needs a signed Daymark build with App Groups and CloudKit, and an iCloud account."
            case .invalidShare: "This invitation is no longer available or belongs to another app."
            case .privateEvent: "Private events can’t be shared."
            }
        }
    }

    private static func service() async throws -> CKContainer {
        guard DaymarkStore.hasSharedContainer,
              let identifier = Bundle.main.object(forInfoDictionaryKey: "DaymarkCloudContainer") as? String,
              !identifier.isEmpty else { throw Failure.unavailable }
        let container = CKContainer(identifier: identifier)
        guard try await container.accountStatus() == .available else { throw Failure.unavailable }
        return container
    }

    private static func recordID(_ event: CountdownEvent) -> CKRecord.ID {
        let zone = CKRecordZone.ID(zoneName: zoneName, ownerName: event.sharedOwner ?? CKCurrentUserDefaultName)
        return CKRecord.ID(recordName: event.sharedRecordName ?? event.id.uuidString, zoneID: zone)
    }

    private static func apply(_ event: CountdownEvent, to record: CKRecord) throws {
        guard event.isShared, !event.isPrivate, event.sharedOwner == nil else { throw Failure.privateEvent }
        record["title"] = event.title as NSString
        record["shortLabel"] = event.shortLabel as NSString
        record["targetDate"] = event.targetDate as NSDate
        record["allDay"] = NSNumber(value: event.allDay)
        record["recurrence"] = event.recurrence as NSString
        record["timeZoneID"] = event.timeZoneID as NSString
        record["calendarSystem"] = event.calendarSystem as NSString
        record["location"] = event.location as NSString
        record["address"] = event.locationAddress as NSString?
        if let point = event.place.point {
            record["pin"] = CLLocation(latitude: point.latitude, longitude: point.longitude)
        } else {
            record["pin"] = nil
        }
    }

    private static func read(_ record: CKRecord, into event: CountdownEvent) throws {
        guard record.recordType == recordType, let title = record["title"] as? String,
              let date = record["targetDate"] as? Date else { throw Failure.invalidShare }
        event.sharedOwner = record.recordID.zoneID.ownerName
        event.sharedRecordName = record.recordID.recordName
        event.isShared = true
        event.title = title
        event.shortLabel = record["shortLabel"] as? String ?? ""
        event.targetDate = date
        event.allDay = (record["allDay"] as? NSNumber)?.boolValue ?? true
        event.recurrence = record["recurrence"] as? String ?? "once"
        event.timeZoneID = record["timeZoneID"] as? String ?? TimeZone.current.identifier
        event.calendarSystem = record["calendarSystem"] as? String ?? "gregorian"
        let pin = (record["pin"] as? CLLocation).flatMap { MapPoint($0.coordinate) }
        event.place = EventPlace(name: record["location"] as? String ?? "", point: pin, address: record["address"] as? String)
    }

    static func prepare(_ event: CountdownEvent) async throws -> CloudInvitation {
        guard event.isShared, !event.isPrivate else { throw Failure.privateEvent }
        let container = try await service()
        let owner = event.sharedOwner == nil
        let db = owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        let id = recordID(event)
        let record: CKRecord
        do {
            record = try await db.record(for: id)
        } catch let error as CKError where owner && [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code) {
            if error.code != .unknownItem {
                _ = try await db.save(CKRecordZone(zoneID: id.zoneID))
            }
            record = CKRecord(recordType: recordType, recordID: id)
        }
        let share: CKShare
        if let shareID = record.share?.recordID {
            guard let existing = try await db.record(for: shareID) as? CKShare else { throw Failure.invalidShare }
            share = existing
        } else {
            guard owner else { throw Failure.invalidShare }
            share = CKShare(rootRecord: record)
            share.publicPermission = .none
        }
        if owner {
            try apply(event, to: record)
            share[CKShare.SystemFieldKey.title] = event.title as NSString
            let result = try await db.modifyRecords(saving: [record, share], deleting: [],
                                                    savePolicy: .ifServerRecordUnchanged, atomically: true)
            guard let rootResult = result.saveResults[record.recordID],
                  let shareResult = result.saveResults[share.recordID] else { throw Failure.invalidShare }
            _ = try rootResult.get()
            guard let saved = try shareResult.get() as? CKShare else { throw Failure.invalidShare }
            return CloudInvitation(event: event, container: container, share: saved)
        }
        return CloudInvitation(event: event, container: container, share: share)
    }

    static func update(_ event: CountdownEvent) async throws {
        let container = try await service()
        let db = container.privateCloudDatabase
        let record = try await db.record(for: recordID(event))
        guard record.share != nil else { throw Failure.invalidShare }
        try apply(event, to: record)
        _ = try await db.save(record)
    }

    static func accept(_ metadata: CKShare.Metadata, context: ModelContext) async throws -> CountdownEvent {
        let container = try await service()
        guard metadata.containerIdentifier == container.containerIdentifier,
              let id = metadata.hierarchicalRootRecordID, id.zoneID.zoneName == zoneName else {
            throw Failure.invalidShare
        }
        if metadata.participantStatus == .pending { _ = try await container.accept(metadata) }
        let record = try await container.sharedCloudDatabase.record(for: id)
        let events = try context.fetch(FetchDescriptor<CountdownEvent>(sortBy: [SortDescriptor(\.targetDate)]))
        let existing = events.first { $0.sharedOwner == id.zoneID.ownerName && $0.sharedRecordName == id.recordName }
        let event = existing ?? CountdownEvent(title: "", targetDate: .now)
        try read(record, into: event)
        if existing == nil { context.insert(event) }
        try context.save()
        return event
    }

    /// Re-read accepted invitations when the app becomes active. Local notes
    /// and the user's archive choice are independent from the owner’s edits.
    static func refresh(_ events: [CountdownEvent], context: ModelContext) async throws {
        let received = events.filter { $0.isShared && $0.sharedOwner != nil }
        guard !received.isEmpty else { return }
        let container = try await service()
        for event in received {
            do {
                let record = try await container.sharedCloudDatabase.record(for: recordID(event))
                if event.isShared && event.sharedOwner != nil { try read(record, into: event) }
            } catch let error as CKError where [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code) {
                detach(event)
            }
        }
        if context.hasChanges { try context.save() }
    }

    static func detach(_ event: CountdownEvent) {
        event.isShared = false
        event.sharedOwner = nil
        event.sharedRecordName = nil
    }
}

struct CloudInvitation: Identifiable {
    let id = UUID()
    let event: CountdownEvent
    let container: CKContainer
    let share: CKShare
}

struct InvitationSheet: UIViewControllerRepresentable {
    let invitation: CloudInvitation
    let stopped: () -> Void
    let failed: (Error) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: invitation.share, container: invitation.container)
        controller.availablePermissions = [.allowPrivate, .allowReadOnly]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let sheet: InvitationSheet
        init(_ sheet: InvitationSheet) { self.sheet = sheet }
        func itemTitle(for csc: UICloudSharingController) -> String? { sheet.invitation.event.title }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            sheet.failed(error)
        }
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) { sheet.stopped() }
    }
}
