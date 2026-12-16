import Domain
import Foundation
import Observation

/// Derechos del usuario, compartidos por toda la app (VIBR2-1131).
///
/// Se actualiza al leer del backend (`refresh()`) y con cada `StoreEvent.entitlementsChanged` de
/// `PurchaseService`: compras, restauraciones y cambios de renovación llegan sin reiniciar la app.
/// Caducar no genera ningún evento, así que mientras hay acceso se vuelve a leer al acabar el periodo.
@Observable
@MainActor
public final class EntitlementsStore: EntitlementsProviding {
    public private(set) var entitlements: Entitlements? {
        didSet {
            if entitlements != oldValue { scheduleExpiryCheck() }
        }
    }

    private static let firstRecheckDelay = Duration.seconds(5)
    private static let maxRecheckDelay = Duration.seconds(300)

    @ObservationIgnored private let repository: any StoreTransactionRepository
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var expiryCheck: Task<Void, Never>?
    @ObservationIgnored private var listener: Task<Void, Never>?
    /// Cambia al limpiar, para descartar lecturas de la sesión anterior que lleguen tarde.
    @ObservationIgnored private var generation = 0

    public convenience init(repository: any StoreTransactionRepository) {
        self.init(repository: repository, now: { .now }, sleep: { try await Task.sleep(for: $0) })
    }

    init(
        repository: any StoreTransactionRepository,
        now: @escaping @Sendable () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        self.repository = repository
        self.now = now
        self.sleep = sleep
    }

    /// Espera al fin del periodo y relee. Si la respuesta no cambia (fallo de red o reloj
    /// adelantado), reintenta cada vez más espaciado; si cambia, `didSet` programa otra.
    private func scheduleExpiryCheck() {
        expiryCheck?.cancel()
        expiryCheck = nil
        guard let entitlements, entitlements.hasActiveSubscription,
              let end = entitlements.subscription?.currentPeriodEnd
        else { return }

        let untilEnd = Duration.seconds(max(end.timeIntervalSince(now()), 0) + 1)
        let sleep = sleep
        expiryCheck = Task { [weak self] in
            var delay = untilEnd
            var recheckDelay = Self.firstRecheckDelay
            while true {
                do { try await sleep(delay) } catch { return }
                guard !Task.isCancelled, let self else { return }
                await self.refresh()
                delay = recheckDelay
                recheckDelay = min(recheckDelay * 2, Self.maxRecheckDelay)
            }
        }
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
