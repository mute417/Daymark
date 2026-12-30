import CloudKit
import SwiftUI
import SwiftData
import UserNotifications

extension Notification.Name {
    static let daymarkEventsChanged = Notification.Name("Daymark.EventsChanged")
}

@main
struct DaymarkApp: App {
    @UIApplicationDelegateAdaptor(DaymarkDelegate.self) private var delegate
    @AppStorage("daymark.themeMode") private var theme: ThemeMode = .system
    private let storage: Result<ModelContainer, Error>

    init() {
        storage = Result {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-daymarkUITest") {
                UserDefaults.standard.set("Bar", forKey: "daymark.layout")
                let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
                return try ModelContainer(for: CountdownEvent.self, MemoryEntry.self, configurations: config)
            }
            #endif
            return try DaymarkStore.makeContainer()
        }
    }

    var body: some Scene {
        WindowGroup {
            switch storage {
            case let .success(container):
                DaymarkRoot()
                    .modelContainer(container)
                    .preferredColorScheme(theme.scheme)
            case let .failure(error):
                ContentUnavailableView("Couldn’t open Daymark", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("Your data has not been reset. \(error.localizedDescription)"))
            }
        }
    }
}

/// Retain cold-launch routes until the SwiftUI window has appeared.
@MainActor
final class OpenRequests: ObservableObject {
    static let shared = OpenRequests()
    @Published var eventID: UUID?
    @Published var invitation: CKShare.Metadata?
}

final class DaymarkDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = DaymarkSceneDelegate.self
        return configuration
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        if let raw = response.notification.request.content.userInfo["eventID"] as? String {
            await MainActor.run { OpenRequests.shared.eventID = UUID(uuidString: raw) }
        }
    }
}

final class DaymarkSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata {
            OpenRequests.shared.invitation = metadata
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        OpenRequests.shared.invitation = metadata
    }
}
