import Domain
import Foundation

/// Acceso a la reproducción contra `vibra-backend` (VIBR2-1136).
///
/// El backend decide el acceso; aquí solo se traduce su respuesta. Las URL firmadas no se
/// guardan ni se registran.
public struct RemoteStreamingRepository: StreamingRepository {
    private static let lockedProblemType = "urn:vibra:problem:playback-locked"

    private let client: Client
    private let session: TokenRefresher

    public init(connection: APIConnection) {
        client = connection.client
        session = connection.session
    }

    public func streamAccess(trackID: String) async throws -> StreamAccess {
        try await mappingContentErrors {
            switch try await client.getTrackStream(path: .init(id: trackID)) {
            case .ok(let ok):
                guard let url = URL(string: try ok.body.json.url) else { throw ContentError.unexpected }
                return .granted(url: url)
            case .forbidden(let forbidden):
                switch forbidden.body {
                case .applicationProblemJson(let problem):
                    guard problem._type == Self.lockedProblemType else { throw ContentError.unexpected }
                    return .locked(previewURL: problem.previewUrl.flatMap { URL(string: $0) })
                }
            case .unauthorized:
                // Sigue en 401 después de renovar: la cuenta ya no sirve.
                await session.expireSession()
                throw ContentError.sessionExpired
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }
}
