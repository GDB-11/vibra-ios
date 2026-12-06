import Domain
import Observation

/// Derechos del usuario, compartidos por toda la app (VIBR2-1131).
///
/// Se actualiza al leer del backend (`refresh()`) y con cada `StoreEvent.entitlementsChanged` de
/// `PurchaseService`: compras, restauraciones y cambios de renovación llegan sin reiniciar la app.
@Observable
@MainActor
public final class EntitlementsStore: EntitlementsProviding {
    public private(set) var entitlements: Entitlements?

    @ObservationIgnored private let repository: any StoreTransactionRepository
    @ObservationIgnored private var listener: Task<Void, Never>?
    /// Cambia al limpiar, para descartar lecturas de la sesión anterior que lleguen tarde.
    @ObservationIgnored private var generation = 0

    public init(repository: any StoreTransactionRepository) {
        self.repository = repository
    }

    /// Escucha los eventos de `PurchaseService.events()`. Solo la última llamada queda activa.
    public func listen(to events: AsyncStream<StoreEvent>) {
        listener?.cancel()
        listener = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                if case .entitlementsChanged(let entitlements) = event {
                    self.entitlements = entitlements
                }
            }
        }
    }

    /// Si falla, conserva lo último que se sabía: los candados no se cierran por un fallo de red.
    public func refresh() async {
        let session = generation
        guard let latest = try? await repository.entitlements(), session == generation else { return }
        entitlements = latest
    }

    /// Al cerrar sesión: nada de la cuenta anterior debe verse en la siguiente.
    public func clear() {
        generation += 1
        entitlements = nil
    }
}
