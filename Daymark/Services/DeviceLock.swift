import LocalAuthentication
import SwiftUI

enum DeviceLock {
    static var methodName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "passcode"
        }
    }

    static func authenticate(using context: LAContext) async throws -> Bool {
        let biometrics = LAPolicy.deviceOwnerAuthenticationWithBiometrics
        let policy: LAPolicy = context.canEvaluatePolicy(biometrics, error: nil)
            ? biometrics : .deviceOwnerAuthentication
        // Don't retry an unsuccessful biometric prompt with a weaker policy.
        if policy == biometrics { context.localizedFallbackTitle = "" }
        do {
            return try await context.evaluatePolicy(policy, localizedReason: "Unlock Daymark.")
        } catch let error as LAError where [.userCancel, .systemCancel, .appCancel].contains(error.code) {
            return false
        }
    }
}

/// Only a cold launch or a device data-protection transition expires a session.
/// A biometrics prompt, Control Center and ordinary app switches are transient.
struct LockSession {
    private(set) var enabled: Bool
    private(set) var locked: Bool
    private(set) var attempt: UUID?
    private(set) var promptPending: Bool

    init(enabled: Bool) {
        self.enabled = enabled
        locked = enabled
        promptPending = enabled
    }

    mutating func deviceLocked() {
        attempt = nil
        locked = enabled
        promptPending = enabled
    }

    mutating func begin() -> UUID? {
        guard attempt == nil else { return nil }
        let id = UUID()
        attempt = id
        promptPending = false
        return id
    }

    @discardableResult
    mutating func finish(_ id: UUID, success: Bool, enable: Bool) -> Bool {
        // Discard callbacks from a prompt invalidated by a later device lock.
        guard attempt == id else { return false }
        attempt = nil
        if success {
            enabled = enable
            locked = false
        }
        return true
    }
}

@MainActor
final class DaymarkAccess: ObservableObject {
    static let key = "daymark.appLock"
    @Published private(set) var session: LockSession
    @Published var error: String?
    private var context: LAContext?
    #if DEBUG
    private var testAttempts = 0
    #endif

    init() {
        session = LockSession(enabled: UserDefaults.standard.bool(forKey: Self.key))
    }

    func deviceLocked() {
        session.deviceLocked()
        context?.invalidate()
        context = nil
        error = nil
    }

    func activate() {
        guard UIApplication.shared.isProtectedDataAvailable else {
            deviceLocked()
            return
        }
        if session.promptPending { authenticate() }
    }

    func setEnabled(_ enabled: Bool) {
        guard !session.locked, enabled != session.enabled else { return }
        authenticate(enable: enabled)
    }

    func authenticate(enable: Bool = true) {
        guard let id = session.begin() else { return }
        error = nil
        let current = LAContext()
        context = current
        Task {
            let success: Bool
            var message: String?
            do {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-daymarkUITest") {
                    testAttempts += 1
                    let arguments = ProcessInfo.processInfo.arguments
                    success = !arguments.contains("-denyAuthentication")
                        && (!arguments.contains("-oneAuthentication") || testAttempts == 1)
                } else {
                    success = try await DeviceLock.authenticate(using: current)
                }
                #else
                success = try await DeviceLock.authenticate(using: current)
                #endif
            } catch {
                message = error.localizedDescription
                success = false
            }
            guard session.finish(id, success: success, enable: enable) else { return }
            context = nil
            if success {
                UserDefaults.standard.set(enable, forKey: Self.key)
            } else {
                error = message
            }
        }
    }
}

struct AccessGate: View {
    @StateObject private var access = DaymarkAccess()
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var requests = OpenRequests.shared

    var body: some View {
        Group {
            if access.session.locked {
                DaymarkCover {
                    VStack(spacing: 14) {
                        if access.session.attempt != nil {
                            ProgressView("Unlocking…").tint(.white)
                        } else {
                            Button { access.authenticate() } label: {
                                Label("Unlock with \(DeviceLock.methodName)", systemImage: "lock.open.fill")
                                    .font(.headline).padding(.vertical, 6).padding(.horizontal, 12)
                            }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                            .accessibilityIdentifier("access.unlock")
                        }
                        if let error = access.error {
                            Text(error).font(.footnote).multilineTextAlignment(.center)
                        }
                    }
                }
            } else {
                DaymarkRoot().environmentObject(access)
            }
        }
        .onChange(of: phase, initial: true) { _, state in
            if state == .active { access.activate() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            access.deviceLocked()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            // Also catch an unlock delivered after suspension.
            if !access.session.locked { access.deviceLocked() }
            if phase == .active { access.activate() }
        }
        .onOpenURL { url in
            if url.scheme == "daymark", url.host == "event" {
                requests.eventID = UUID(uuidString: url.lastPathComponent)
            }
        }
    }
}

struct DaymarkCover<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "20274F"), Color(hex: "0B1222")],
                           startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            VStack(spacing: 24) {
                Image("CalendarMark").resizable().scaledToFit().frame(width: 100, height: 100)
                    .accessibilityHidden(true)
                Text("Daymark").font(.largeTitle.bold())
                content()
            }
            .padding(24)
            .foregroundStyle(.white)
        }
        .environment(\.colorScheme, .dark)
    }
}
