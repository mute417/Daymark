import CloudKit
import SwiftUI
import SwiftData
import UserNotifications

extension Notification.Name {
    static let daymarkRefreshWidgets = Notification.Name("Daymark.RefreshWidgets")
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
                return try PreviewStore.make()
            }
            #endif
            let container = try DaymarkStore.makeContainer()
            // On upgrade, previously protected events stay behind authentication.
            if UserDefaults.standard.object(forKey: DaymarkAccess.key) == nil {
                var query = FetchDescriptor<CountdownEvent>(predicate: #Predicate { $0.isPrivate })
                query.fetchLimit = 1
                let protect = try !container.mainContext.fetch(query).isEmpty
                UserDefaults.standard.set(protect, forKey: DaymarkAccess.key)
            }
            return container
        }
    }

    var body: some Scene {
        WindowGroup {
            switch storage {
            case let .success(container):
                AccessGate()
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
    @Published var importID: UUID?
    @Published var notesBatch: NotesBatch?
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
    // Cover sheets as well as the main view in the app switcher. This window
    // never becomes key and never appears for the system Face ID prompt.
    private var cover: UIWindow?

    func sceneDidEnterBackground(_ scene: UIScene) {
        guard UserDefaults.standard.bool(forKey: DaymarkAccess.key),
              let windowScene = scene as? UIWindowScene, cover == nil else { return }
        let window = UIWindow(windowScene: windowScene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: DaymarkCover { EmptyView() })
        window.isUserInteractionEnabled = false
        window.isHidden = false
        cover = window
    }

    func sceneWillEnterForeground(_ scene: UIScene) { removeCover() }
    func sceneDidBecomeActive(_ scene: UIScene) { removeCover() }

    private func removeCover() {
        cover?.isHidden = true
        cover = nil
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata {
            OpenRequests.shared.invitation = metadata
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        OpenRequests.shared.invitation = metadata
    }
}
