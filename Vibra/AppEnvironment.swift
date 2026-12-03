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
    let catalog: any CatalogRepository
    let search: any SearchRepository
    let library: any LibraryRepository
    let streaming: any StreamingRepository
    let billing: any BillingRepository
    let playback: any PlaybackControlling

    /// La app: cuentas contra el backend; el resto todavía usa datos de ejemplo.
    static func live() -> AppEnvironment {
        make(auth: RemoteAuthRepository(baseURL: apiBaseURL()))
    }

    /// Sin red, para las vistas previas.
    static func sample() -> AppEnvironment {
        make(auth: SampleAuthRepository())
    }

    /// La dirección viene del ajuste de compilación `VIBRA_API_BASE_URL`.
    private static func apiBaseURL() -> URL {
        guard let text = Bundle.main.object(forInfoDictionaryKey: "VibraAPIBaseURL") as? String,
              let url = URL(string: text), url.host() != nil
        else { preconditionFailure("Falta VIBRA_API_BASE_URL o no es una URL válida") }
        return url
    }

    private static func make(auth: any AuthRepository) -> AppEnvironment {
        // TEMPORAL: ver PENDIENTE-fuente-de-audio.md.
        #if DEBUG
        let streaming = DebugStreamingRepository()
        #else
        let streaming = SampleStreamingRepository()
        #endif

        return AppEnvironment(
            auth: auth,
            catalog: SampleCatalogRepository(),
            search: SampleSearchRepository(),
            library: SampleLibraryRepository(),
            streaming: streaming,
            billing: SampleBillingRepository(),
            playback: PlaybackService(streaming: streaming)
        )
    }
}
