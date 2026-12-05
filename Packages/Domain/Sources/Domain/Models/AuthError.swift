/// Fallos de cuenta y sesión que la interfaz distingue.
public enum AuthError: Error, Equatable, Sendable {
    case invalidCredentials
    case emailTaken
    /// Mensajes del servidor, ya en español.
    case invalidInput([String])
    case sessionExpired
    /// El servidor limita la frecuencia de las solicitudes (429); hay que esperar antes de repetir.
    case tooManyRequests
    case offline
    case unexpected
}
