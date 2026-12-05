/// Fallos al pedir contenido (catálogo y reproducción) que la interfaz distingue.
public enum ContentError: Error, Equatable, Sendable {
    case offline
    case sessionExpired
    /// El backend no tiene la pista o su audio (404).
    case notFound
    /// El servidor limita la frecuencia de las solicitudes (429).
    case tooManyRequests
    case unexpected
}
