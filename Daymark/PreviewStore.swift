#if DEBUG
import Foundation
import SwiftData

/// Synthetic data used only by the UI test process. Release builds always
/// open the user's store, and ordinary launches never insert examples.
@MainActor
enum PreviewStore {
    static func make() throws -> ModelContainer {
        let arguments = ProcessInfo.processInfo.arguments
        UserDefaults.standard.set(arguments.contains("-appLocked"), forKey: DaymarkAccess.key)
        let gallery = arguments.contains("-daymarkGallery")
        UserDefaults.standard.set("Bar", forKey: "daymark.layout")
        UserDefaults.standard.set(gallery ? "Dark" : "Light", forKey: "daymark.themeMode")
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let store = try ModelContainer(for: CountdownEvent.self, MemoryEntry.self, configurations: config)
        guard gallery else { return store }

        let context = store.mainContext
        let today = Calendar.current.startOfDay(for: Date())
        func days(_ delta: Int) -> Date {
            Calendar.current.date(byAdding: .day, value: delta, to: today) ?? today
        }
        let trip = ExampleCountdown.japanTrip()
        trip.isPinned = true
        trip.createdAt = days(-130)
        trip.notificationsEnabled = true
        trip.reminderOffsets = [0, 1, 7]
        context.insert(trip)
        for (offset, text) in [(-35, "Booked flights"), (-15, "Hotel confirmed"), (-3, "Itinerary ready")] {
            let memory = MemoryEntry(date: days(offset), text: text)
            if offset == -3 { memory.photoData = trip.photoData }
            context.insert(memory)
            memory.event = trip
        }

        let dinner = CountdownEvent(title: "Birthday dinner", targetDate: days(8))
        dinner.location = "The Terrace"
        dinner.createdAt = days(-15)
        dinner.backgroundMode = "color"
        dinner.accentHex = "E11D48"
        context.insert(dinner)

        let launch = CountdownEvent(title: "Product Launch", targetDate: days(17))
        launch.createdAt = days(-33)
        launch.location = "TRX Exchange 106"
        launch.notificationsEnabled = true
        launch.reminderOffsets = [0, 1, 3]
        context.insert(launch)

        let weekend = CountdownEvent(title: "Weekend Getaway", targetDate: days(18))
        weekend.location = "Seaside"
        weekend.createdAt = days(-9)
        context.insert(weekend)
        context.insert(CountdownEvent(title: "Winter concert", targetDate: days(-3)))
        try context.save()
        return store
    }
}
#endif
