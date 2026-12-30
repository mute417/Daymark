import LocalAuthentication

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

    static func authenticate() async throws -> Bool {
        let context = LAContext()
        let biometrics = LAPolicy.deviceOwnerAuthenticationWithBiometrics
        let policy: LAPolicy = context.canEvaluatePolicy(biometrics, error: nil)
            ? biometrics : .deviceOwnerAuthentication
        // Don't retry an unsuccessful biometric prompt with a weaker policy.
        if policy == biometrics { context.localizedFallbackTitle = "" }
        do {
            return try await context.evaluatePolicy(policy, localizedReason: "Unlock this private countdown.")
        } catch let error as LAError where [.userCancel, .systemCancel, .appCancel].contains(error.code) {
            return false
        }
    }
}
