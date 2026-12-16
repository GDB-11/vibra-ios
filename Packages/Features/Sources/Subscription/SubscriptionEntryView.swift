import DesignSystem
import Domain
import SwiftUI

/// Muro de pago o estado de la suscripción, según los derechos del usuario.
public struct SubscriptionEntryView: View {
    @State private var viewModel: SubscriptionEntryViewModel
    private let makePaywall: () -> PaywallViewModel
    private let onClose: () -> Void

    public init(
        viewModel: SubscriptionEntryViewModel,
        makePaywall: @escaping () -> PaywallViewModel,
        onClose: @escaping () -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.makePaywall = makePaywall
        self.onClose = onClose
    }

    public var body: some View {
        // ZStack y no Group: así `.task` no se reinicia al cambiar de destino.
        ZStack {
            switch viewModel.destination {
            case .loading, .failed:
                pending
            case .paywall:
                PaywallView(viewModel: makePaywall(), onClose: onClose)
            case .status:
                if let entitlements = viewModel.currentEntitlements {
                    SubscriptionStatusView(
                        entitlements: entitlements,
                        onShowPlans: { viewModel.showPlans() },
                        onClose: onClose
                    )
                }
            }
        }
        .task { await viewModel.load() }
        .onChange(of: viewModel.currentEntitlements) { viewModel.resolve() }
    }

    private var pending: some View {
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

            AsyncContentView(
                value: Bool?.none,
                hasFailed: viewModel.destination == .failed,
                errorMessage: String(localized: "No se pudo cargar tu suscripción.")
            ) {
                await viewModel.load()
            } content: { _ in
                EmptyView()
            }
            .frame(maxHeight: .infinity)
        }
        .background { AeroBackground() }
    }
}
