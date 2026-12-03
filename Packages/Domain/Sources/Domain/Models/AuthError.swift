/// Fallos de cuenta y sesión que la interfaz distingue.
public enum AuthError: Error, Equatable, Sendable {
    case invalidCredentials
    case emailTaken
    /// Mensajes del servidor, ya en español.
    case invalidInput([String])
    case sessionExpired
    case offline
    case unexpected
}
