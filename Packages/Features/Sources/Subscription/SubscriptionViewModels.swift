import Domain
import Foundation
import Observation

/// Ejecuta una compra, avisa de su resultado y evita que se lance dos veces a la vez.
@Observable
@MainActor
final class PurchaseRunner {
    var isBusy = false
    var notice: BillingNotice?

    private let entitlements: (any EntitlementsProviding)?

    init(entitlements: (any EntitlementsProviding)?) {
        self.entitlements = entitlements
    }

    /// Devuelve `true` si la compra terminó y la pantalla puede cerrarse.
    func run(_ purchase: () async throws -> BillingOutcome) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        notice = nil
        defer { isBusy = false }
        do {
            let outcome = try await purchase()
            notice = BillingNotice(outcome: outcome)
            if outcome != .cancelled { await entitlements?.refresh() }
            return outcome == .completed
        } catch is CancellationError {
            return false
        } catch let error as BillingError {
            notice = BillingNotice(error: error)
            // Con «ya lo tienes» los derechos locales estaban desfasados.
            if error == .alreadyOwned { await entitlements?.refresh() }
            return false
        } catch {
            notice = BillingNotice(error: .unexpected)
            return false
        }
    }
}

@Observable
@MainActor
public final class LockedContentViewModel {
    public let track: Track
    /// `false` si el backend no ofreció vista previa.
    public let hasPreview: Bool

    private let billing: any BillingRepository
    private let runner: PurchaseRunner

    public init(
        track: Track,
        hasPreview: Bool = true,
        billing: any BillingRepository,
        entitlements: (any EntitlementsProviding)? = nil
    ) {
        self.track = track
        self.hasPreview = hasPreview
        self.billing = billing
        runner = PurchaseRunner(entitlements: entitlements)
    }

    public var notice: BillingNotice? { runner.notice }
    public var isPurchasing: Bool { runner.isBusy }

    public func dismissNotice() { runner.notice = nil }

    public var explanation: String {
        if hasPreview {
            String(localized: "\"\(track.title)\" requiere una suscripción o la compra de la pista. Puedes escuchar una vista previa de 30 segundos.")
        } else {
            String(localized: "\"\(track.title)\" requiere una suscripción o la compra de la pista. No tiene vista previa.")
        }
    }

    /// Devuelve `true` si la hoja puede cerrarse.
    public func buyTrack() async -> Bool {
        await runner.run { try await billing.purchaseTrack(track) }
    }
}

@Observable
@MainActor
public final class AlbumPurchaseViewModel {
    public let album: Album

    private let billing: any BillingRepository
    private let runner: PurchaseRunner

    public init(album: Album, billing: any BillingRepository, entitlements: (any EntitlementsProviding)? = nil) {
        self.album = album
        self.billing = billing
        runner = PurchaseRunner(entitlements: entitlements)
    }

    public var notice: BillingNotice? { runner.notice }
    public var isPurchasing: Bool { runner.isBusy }

    public func dismissNotice() { runner.notice = nil }

    /// Devuelve `true` si la hoja puede cerrarse.
    public func buyAlbum() async -> Bool {
        await runner.run { try await billing.purchaseAlbum(album) }
    }
}

@Observable
@MainActor
public final class PaywallViewModel {
    public var selectedPlan: Plan.Interval = .annual
    public private(set) var state: LoadState<[Plan]> = .idle

    private let billing: any BillingRepository
    private let entitlements: (any EntitlementsProviding)?
    private let runner: PurchaseRunner

    public init(billing: any BillingRepository, entitlements: (any EntitlementsProviding)? = nil) {
        self.billing = billing
        self.entitlements = entitlements
        runner = PurchaseRunner(entitlements: entitlements)
    }

    public var notice: BillingNotice? { runner.notice }
    public var isPurchasing: Bool { runner.isBusy }

    public func dismissNotice() { runner.notice = nil }

    public func load() async {
        state = state.reloading
        do {
            state = .loaded(try await billing.plans())
        } catch is CancellationError {
            return
        } catch {
            state = .failed
        }
    }

    /// Ahorro del plan anual frente a doce mensualidades, en porcentaje entero.
    public var annualSavingsPercent: Int? {
        guard let plans = state.value,
              let monthly = plans.first(where: { $0.interval == .monthly }),
              let annual = plans.first(where: { $0.interval == .annual }),
              monthly.price.currencyCode == annual.price.currencyCode
        else { return nil }
        let yearly = monthly.price.cents * 12
        guard yearly > annual.price.cents else { return nil }
        return Int((Double(yearly - annual.price.cents) / Double(yearly) * 100).rounded())
    }

    /// Devuelve `true` si el muro de pago puede cerrarse.
    public func subscribe() async -> Bool {
        guard let plan = state.value?.first(where: { $0.interval == selectedPlan }) else { return false }
        return await runner.run { try await billing.subscribe(toPlan: plan.id) }
    }

    public func restorePurchases() async {
        guard !runner.isBusy else { return }
        runner.isBusy = true
        runner.notice = nil
        defer { runner.isBusy = false }
        do {
            let restored = try await billing.restorePurchases()
            await entitlements?.refresh()
            let hasAnything = restored.hasActiveSubscription
                || !restored.purchasedTrackIDs.isEmpty
                || !restored.purchasedAlbumIDs.isEmpty
            runner.notice = .info(hasAnything
                ? String(localized: "Compras restauradas.")
                : String(localized: "No hay compras que restaurar."))
        } catch is CancellationError {
            return
        } catch let error as BillingError {
            runner.notice = BillingNotice(error: error)
        } catch {
            runner.notice = BillingNotice(error: .unexpected)
        }
    }
}
