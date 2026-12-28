import LocalAuthentication

enum Biometrics {
    static func confirm() async -> Bool {
        let c = LAContext()
        var error: NSError?
        // Without a passcode there is nothing to check against, so do not lock the person out.
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Abrir sua biblioteca"))) ?? false
    }

    static var name: String {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch c.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return String(localized: "senha do aparelho")
        }
    }
}
