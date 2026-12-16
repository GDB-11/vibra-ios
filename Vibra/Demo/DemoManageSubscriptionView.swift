#if DEMO_STORE
import DesignSystem
import Domain
import Store
import SwiftUI

struct DemoManageSubscriptionView: View {
    @State private var viewModel: DemoManageSubscriptionViewModel
    private let onClose: () -> Void

    init(viewModel: DemoManageSubscriptionViewModel, onClose: @escaping () -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onClose = onClose
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        VStack(spacing: 16) {
            Text(String(localized: "Gestionar suscripción"))
                .font(.title3.bold())
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text(String(localized: "Suscripción de demostración. No se cobra nada."))
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)

            switch viewModel.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            case .failed:
                Text(String(localized: "No se pudo cargar la suscripción."))
                    .font(.footnote)
                    .foregroundStyle(Theme.error)
                Button(String(localized: "Reintentar")) {
                    Task { await viewModel.load() }
                }
                .buttonStyle(AeroSecondaryButtonStyle())
            case .loaded:
                details
            }

            Spacer(minLength: 0)

            Button(action: onClose) {
                Text(String(localized: "Cerrar"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AeroSecondaryButtonStyle())
        }
        .padding(24)
        .background { AeroBackground() }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await viewModel.load() }
        .alert(String(localized: "¿Cancelar la suscripción?"), isPresented: $viewModel.isConfirming) {
            Button(String(localized: "Cancelar suscripción"), role: .destructive) {
                Task { await viewModel.confirmCancellation() }
            }
            Button(String(localized: "Mantener"), role: .cancel) {}
        } message: {
            Text(String(localized: "No se renovará. Conservarás el acceso hasta que termine el periodo."))
        }
    }

    @ViewBuilder
    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(viewModel.planName)
                .font(.headline)
                .foregroundStyle(.white)
            Text(viewModel.summary.title)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            if let date = viewModel.expirationText {
                Text(String(localized: "Fin del periodo: \(date)"))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
            if viewModel.endsAtPeriodEnd {
                Text(String(localized: "Tu suscripción termina al final del periodo."))
                    .font(.footnote.bold())
                    .foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .aeroCard()

        if viewModel.cancellationFailed {
            Text(String(localized: "No se pudo cancelar. Inténtalo de nuevo."))
                .font(.footnote)
                .foregroundStyle(Theme.error)
        }
        if viewModel.canCancel {
            Button {
                viewModel.requestCancellation()
            } label: {
                Text(String(localized: "Cancelar suscripción"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AeroSecondaryButtonStyle(foreground: Theme.destructive))
            .disabled(viewModel.isCancelling)
        }
    }
}
#endif
