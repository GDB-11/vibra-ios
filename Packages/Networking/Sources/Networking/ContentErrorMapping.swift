import Domain
import Foundation
import OpenAPIRuntime

/// Ejecuta una petición de contenido y traduce sus fallos a `ContentError`.
///
/// No conserva el error original: el del cliente generado puede incluir la solicitud o la respuesta.
func mappingContentErrors<Value: Sendable>(
    _ operation: () async throws -> Value
) async throws -> Value {
    do {
        return try await operation()
    } catch {
        // Un fallo al renovar la sesión llega envuelto dos veces.
        var cause: any Error = error
        while let clientError = cause as? ClientError {
            cause = clientError.underlyingError
        }
        switch cause {
        case let contentError as ContentError:
            throw contentError
        case let fullError as PlaylistFullError:
            throw fullError
        case let authError as AuthError where authError == .sessionExpired:
            throw ContentError.sessionExpired
        case let authError as AuthError where authError == .tooManyRequests:
            throw ContentError.tooManyRequests
        case is CancellationError:
            throw CancellationError()
        case let urlError as URLError:
            if urlError.code == .cancelled { throw CancellationError() }
            throw ContentError.offline
        default:
            throw ContentError.unexpected
        }
    }
}
