import DesignSystem
import Domain
import SwiftUI

/// Plan, estado y fecha de renovación o de fin de acceso (VIBR2-1254).
struct SubscriptionStatusView: View {
    let entitlements: Entitlements
    let onShowPlans: () -> Void
    let onClose: () -> Void

    var body: some View {
        let summary = SubscriptionSummary(entitlements: entitlements)

        VStack(spacing: 0) {
            HStack {
                Spacer()
                AeroCircleButton(
                    systemImage: "xmark",
                    accessibilityLabel: String(localized: "Cerrar"),
                    action: onClose
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            ScrollView {
                VStack(spacing: 20) {
                    Text(String(localized: "Tu suscripción"))
                        .font(.title.bold())
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)

                    VStack(spacing: 0) {
                        if let subscription = entitlements.subscription {
                            row(String(localized: "Plan"), value: name(of: subscription.interval))
                            Divider().overlay(.white.opacity(0.14))
                        }
                        row(String(localized: "Estado"), value: summary.title)
                        if let detail = summary.detail {
                            Divider().overlay(.white.opacity(0.14))
                            Text(detail)
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        }
                    }
                    .aeroCard(.subtle, cornerRadius: 16)

                    if !entitlements.hasActiveSubscription {
                        Button(action: onShowPlans) {
                            Text(String(localized: "Ver planes"))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(AeroPrimaryButtonStyle())
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 10)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .background { AeroBackground() }
    }

    private func row(_ title: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
                .foregroundStyle(.white)
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }

    private func name(of interval: Plan.Interval) -> String {
        switch interval {
        case .monthly: String(localized: "Mensual")
        case .annual: String(localized: "Anual")
        }
    }
}

private func previewEntitlements(
    status: SubscriptionState.Status,
    cancels: Bool = false
) -> Entitlements {
    Entitlements(
        hasActiveSubscription: status == .active,
        subscription: SubscriptionState(
            planID: "plan",
            interval: .annual,
            status: status,
            currentPeriodEnd: .now,
            cancelsAtPeriodEnd: cancels
        )
    )
}

#Preview("Activa") {
    SubscriptionStatusView(entitlements: previewEntitlements(status: .active), onShowPlans: {}, onClose: {})
        .preferredColorScheme(.dark)
}

#Preview("Cancelada con acceso") {
    SubscriptionStatusView(
        entitlements: previewEntitlements(status: .active, cancels: true),
        onShowPlans: {},
        onClose: {}
    )
    .preferredColorScheme(.dark)
}

#Preview("Caducada") {
    SubscriptionStatusView(entitlements: previewEntitlements(status: .expired), onShowPlans: {}, onClose: {})
        .preferredColorScheme(.dark)
}
