import Domain
import Foundation

/// Permiso de descarga contra `vibra-backend` (VIBR2-1224).
///
/// El backend decide el acceso y hasta cuándo dura; aquí solo se traduce su respuesta. Las URL
/// firmadas no se guardan ni se registran.
public struct RemoteDownloadAccessRepository: DownloadAccessRepository {
    private static let lockedProblemType = "urn:vibra:problem:download-locked"

    private let client: Client
    private let session: TokenRefresher

    public init(connection: APIConnection) {
        client = connection.client
        session = connection.session
    }

    public func downloadAccess(trackID: String) async throws -> DownloadGrant {
        try await mappingContentErrors {
            switch try await client.getTrackDownload(path: .init(id: trackID)) {
            case .ok(let ok):
                let body = try ok.body.json
                guard let url = URL(string: body.url) else { throw ContentError.unexpected }
                return .granted(url: url, availableUntil: body.availableUntil)
            case .forbidden(let forbidden):
                switch forbidden.body {
                case .applicationProblemJson(let problem):
                    guard problem._type == Self.lockedProblemType else { throw ContentError.unexpected }
                    return .locked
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
