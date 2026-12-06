import Foundation

public struct UserProfile: Hashable, Sendable {
    public let displayName: String
    public let email: String

    public init(displayName: String, email: String) {
        self.displayName = displayName
        self.email = email
    }

    /// Iniciales para el avatar.
    public var initials: String {
        String(displayName.split(separator: " ").prefix(2).compactMap(\.first))
    }
}

public struct Plan: Identifiable, Hashable, Sendable {
    public enum Interval: String, Hashable, Sendable {
        case monthly
        case annual
    }

    /// Código público del plan (UUID); se envía como `planCode` al suscribirse.
    public let id: String
    public let interval: Interval
    public let price: Money
    /// Identificador del producto en StoreKit.
    public let storeProductID: String?

    public init(id: String, interval: Interval, price: Money, storeProductID: String? = nil) {
        self.id = id
        self.interval = interval
        self.price = price
        self.storeProductID = storeProductID
    }
}

/// Suscripción vigente o, si no la hay, la más reciente.
public struct SubscriptionState: Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        case active
        case canceled
        case pastDue
        case expired
    }

    public let planID: Plan.ID
    public let interval: Plan.Interval
    public let status: Status
    public let currentPeriodEnd: Date
    /// La renovación está cancelada: el acceso dura hasta `currentPeriodEnd`.
    public let cancelsAtPeriodEnd: Bool

    public init(
        planID: Plan.ID,
        interval: Plan.Interval,
        status: Status,
        currentPeriodEnd: Date,
        cancelsAtPeriodEnd: Bool
    ) {
        self.planID = planID
        self.interval = interval
        self.status = status
        self.currentPeriodEnd = currentPeriodEnd
        self.cancelsAtPeriodEnd = cancelsAtPeriodEnd
    }
}

/// Derechos del usuario tal como los entrega el backend.
public struct Entitlements: Hashable, Sendable {
    public let hasActiveSubscription: Bool
    /// `nil` solo si el usuario nunca se ha suscrito.
    public let subscription: SubscriptionState?
    public let purchasedTrackIDs: Set<String>
    public let purchasedAlbumIDs: Set<String>

    public init(
        hasActiveSubscription: Bool,
        subscription: SubscriptionState? = nil,
        purchasedTrackIDs: Set<String> = [],
        purchasedAlbumIDs: Set<String> = []
    ) {
        self.hasActiveSubscription = hasActiveSubscription
        self.subscription = subscription
        self.purchasedTrackIDs = purchasedTrackIDs
        self.purchasedAlbumIDs = purchasedAlbumIDs
    }
}

extension Entitlements {
    /// Si los derechos del usuario dan acceso completo a la pista (decisión 009).
    public func unlocks(_ track: Track) -> Bool {
        hasActiveSubscription
            || purchasedTrackIDs.contains(track.id)
            || purchasedAlbumIDs.contains(track.albumID)
    }

    public func unlocks(_ album: Album) -> Bool {
        hasActiveSubscription || purchasedAlbumIDs.contains(album.id)
    }
}
