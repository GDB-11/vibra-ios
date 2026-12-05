import Domain
import Foundation
import Networking
import Playback

/// Composición de dependencias de la app.
///
/// Para integrar el resto del backend, sustituye aquí cada `Sample*` por su implementación de Networking.
/// Ninguna funcionalidad necesita cambiar.
struct AppEnvironment {
    let auth: any AuthRepository
    let tracks: any TrackListRepository
    let catalog: any CatalogRepository
    let search: any SearchRepository
    let library: any LibraryRepository
    let streaming: any StreamingRepository
    let billing: any BillingRepository
    let playback: any PlaybackControlling

    /// La app: cuentas, lista de pistas y reproducción contra el backend; el resto todavía
    /// usa datos de ejemplo.
    static func live() -> AppEnvironment {
        // Una sola conexión, para que todos compartan la renovación de la sesión.
        let connection = APIConnection(baseURL: apiBaseURL())
        return make(
            auth: RemoteAuthRepository(connection: connection),
            tracks: RemoteCatalogRepository(connection: connection),
            streaming: RemoteStreamingRepository(connection: connection)
        )
    }

    /// Sin red, para las vistas previas.
    static func sample() -> AppEnvironment {
        make(
            auth: SampleAuthRepository(),
            tracks: SampleTrackListRepository(),
            streaming: SampleStreamingRepository()
        )
    }

    /// La dirección viene del ajuste de compilación `VIBRA_API_BASE_URL`.
    private static func apiBaseURL() -> URL {
        guard let text = Bundle.main.object(forInfoDictionaryKey: "VibraAPIBaseURL") as? String,
              let url = URL(string: text), url.host() != nil
        else { preconditionFailure("Falta VIBRA_API_BASE_URL o no es una URL válida") }
        return url
    }

    private static func make(
        auth: any AuthRepository,
        tracks: any TrackListRepository,
        streaming: any StreamingRepository
    ) -> AppEnvironment {
        AppEnvironment(
            auth: auth,
            tracks: tracks,
            catalog: SampleCatalogRepository(),
            search: SampleSearchRepository(),
            library: SampleLibraryRepository(),
            streaming: streaming,
            billing: SampleBillingRepository(),
            playback: PlaybackService(streaming: streaming)
        )
    }
}
