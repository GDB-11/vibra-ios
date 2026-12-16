import Domain
import Foundation
import Networking
import Persistence
import Playback
import Store

#if DEMO_STORE && !DEBUG
#error("DEMO_STORE solo se puede usar en compilaciones Debug")
#endif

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
    /// Corazones del reproductor y de las listas.
    let likes: LikesStore
    let streaming: any StreamingRepository
    let billing: any BillingRepository
    /// Derechos del usuario que pintan los candados y la insignia.
    let entitlements: any EntitlementsProviding
    let playback: any PlaybackControlling
    /// Canciones guardadas para escuchar sin conexión.
    let downloads: any DownloadsControlling
    /// Compras con StoreKit. `nil` en las vistas previas.
    let purchases: PurchaseService?

    /// La app: cuentas, catálogo, búsqueda, biblioteca, reproducción y compras contra el backend.
    @MainActor
    static func live() -> AppEnvironment {
        // Una sola conexión, para que todos compartan la renovación de la sesión.
        let connection = APIConnection(baseURL: apiBaseURL())
        let transactions = RemoteStoreTransactionRepository(connection: connection)
        let billingCatalog = RemoteBillingCatalogRepository(connection: connection)
        let entitlements = EntitlementsStore(repository: transactions)
        #if DEMO_STORE
        let demoStore = DemoStore.make(
            transactions: transactions,
            catalog: billingCatalog,
            confirm: { await DemoPurchaseDialog.confirm($0) }
        )
        let purchases = demoStore.purchases
        let billing = demoStore.billing
        #else
        let purchases = PurchaseService(repository: transactions)
        let billing = StoreBillingRepository(
            purchases: purchases,
            transactions: transactions,
            catalog: billingCatalog
        )
        #endif
        Task {
            // Escucha `Transaction.updates` desde el arranque (VIBR2-1126).
            await purchases.start()
            entitlements.listen(to: await purchases.events())
        }
        let catalog = RemoteCatalogRepository(connection: connection)
        return make(
            auth: RemoteAuthRepository(connection: connection),
            tracks: catalog,
            catalog: catalog,
            search: catalog,
            library: RemoteLibraryRepository(connection: connection),
            streaming: RemoteStreamingRepository(connection: connection),
            billing: billing,
            entitlements: entitlements,
            downloads: DownloadService.live(
                access: RemoteDownloadAccessRepository(connection: connection),
                catalog: catalog
            ),
            purchases: purchases
        )
    }

    /// Sin red, para las vistas previas.
    @MainActor
    static func sample() -> AppEnvironment {
        make(
            auth: SampleAuthRepository(),
            tracks: SampleTrackListRepository(),
            catalog: SampleCatalogRepository(),
            search: SampleSearchRepository(),
            library: SampleLibraryRepository(),
            streaming: SampleStreamingRepository(),
            billing: SampleBillingRepository(),
            entitlements: SampleEntitlements(),
            downloads: SampleDownloads()
        )
    }

    /// La dirección viene del ajuste de compilación `VIBRA_API_BASE_URL`.
    private static func apiBaseURL() -> URL {
        guard let text = Bundle.main.object(forInfoDictionaryKey: "VibraAPIBaseURL") as? String,
              let url = URL(string: text), url.host() != nil
        else { preconditionFailure("Falta VIBRA_API_BASE_URL o no es una URL válida") }
        return url
    }

    @MainActor
    private static func make(
        auth: any AuthRepository,
        tracks: any TrackListRepository,
        catalog: any CatalogRepository,
        search: any SearchRepository,
        library: any LibraryRepository,
        streaming: any StreamingRepository,
        billing: any BillingRepository,
        entitlements: any EntitlementsProviding,
        downloads: any DownloadsControlling,
        purchases: PurchaseService? = nil
    ) -> AppEnvironment {
        AppEnvironment(
            auth: auth,
            tracks: tracks,
            catalog: catalog,
            search: search,
            library: library,
            likes: LikesStore(repository: library),
            streaming: streaming,
            billing: billing,
            entitlements: entitlements,
            playback: PlaybackService(streaming: streaming, history: library, downloads: downloads),
            downloads: downloads,
            purchases: purchases
        )
    }
}
