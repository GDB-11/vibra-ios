import DesignSystem
import Domain
import SwiftUI

public struct AccountView: View {
    @State private var viewModel: AccountViewModel
    @State private var confirmsCancellation = false
    private let onOpenSubscription: () -> Void
    private let onSignOut: () -> Void

    public init(
        viewModel: AccountViewModel,
        onOpenSubscription: @escaping () -> Void,
        onSignOut: @escaping () -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onOpenSubscription = onOpenSubscription
        self.onSignOut = onSignOut
    }

    public var body: some View {
        AsyncContentView(value: viewModel.state.value, hasFailed: viewModel.state.hasFailed) {
            await viewModel.load()
        } content: { content in
            ScrollView {
                VStack(spacing: 16) {
                    if let notice = viewModel.notice {
                        NoticeBanner(notice.text, isError: notice.kind == .error) { viewModel.notice = nil }
                    }
                    profileCard(content.user)
                    settingsCard()
                    if viewModel.canCancelSubscription {
                        cancelButton
                    }
                    purchasesCard

                    Button {
                        Task {
                            await viewModel.signOut()
                            onSignOut()
                        }
                    } label: {
                        Text(String(localized: "Cerrar sesión"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AeroSecondaryButtonStyle(foreground: Theme.destructive))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
        }
        .background { AeroBackground() }
        .task { await viewModel.load() }
    }

    private func profileCard(_ user: UserProfile) -> some View {
        HStack(spacing: 14) {
            Text(user.initials)
                .font(.title3.bold())
                .foregroundStyle(Theme.navy)
                .frame(width: 52, height: 52)
                .background(Theme.orb, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(user.displayName)
                    .font(.callout.bold())
                    .foregroundStyle(.white)
                Text(user.email)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .aeroCard()
    }

    private func settingsCard() -> some View {
        let summary = viewModel.subscriptionSummary

        return VStack(spacing: 0) {
            Button(action: onOpenSubscription) {
                row(String(localized: "Suscripción"), detail: summary.title, showsChevron: true)
            }
            .buttonStyle(.plain)
            if let detail = summary.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            Divider().overlay(.white.opacity(0.14))
            row(String(localized: "Calidad de audio"), detail: String(localized: "FLAC sin pérdida"))
            Divider().overlay(.white.opacity(0.14))
            row(String(localized: "Idioma"), detail: String(localized: "Español"))
        }
        .aeroCard(.subtle, cornerRadius: 16)
    }

    private var cancelButton: some View {
        Button {
            confirmsCancellation = true
        } label: {
            Text(String(localized: "Cancelar suscripción"))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(AeroSecondaryButtonStyle(foreground: Theme.destructive))
        .disabled(viewModel.isCancelling)
        .confirmationDialog(
            String(localized: "¿Cancelar la suscripción?"),
            isPresented: $confirmsCancellation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "Cancelar suscripción"), role: .destructive) {
                Task { await viewModel.cancelSubscription() }
            }
            Button(String(localized: "Mantener"), role: .cancel) {}
        } message: {
            Text(String(localized: "Conservarás el acceso hasta el final del periodo ya pagado."))
        }
    }

    @ViewBuilder
    private var purchasesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "Mis compras"))
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .padding(16)
                .accessibilityAddTraits(.isHeader)

            if viewModel.purchases.isEmpty && !viewModel.purchasesFailed {
                Text(String(localized: "Aún no has comprado pistas ni álbumes."))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }
            ForEach(viewModel.purchases) { purchase in
                Divider().overlay(.white.opacity(0.14))
                purchaseRow(purchase)
            }
            if viewModel.purchasesFailed {
                Button {
                    Task { await viewModel.loadMorePurchases() }
                } label: {
                    Text(String(localized: "No se pudieron cargar las compras. Reintentar"))
                        .font(.footnote)
                        .foregroundStyle(Theme.error)
                        .padding(16)
                }
                .buttonStyle(.plain)
            } else if viewModel.purchasesCursor != nil {
                Button {
                    Task { await viewModel.loadMorePurchases() }
                } label: {
                    Text(String(localized: "Ver más compras"))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .padding(16)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isLoadingPurchases)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .aeroCard(.subtle, cornerRadius: 16)
    }

    private func purchaseRow(_ purchase: PurchaseRecord) -> some View {
        let kind = switch purchase.itemType {
        case .track: String(localized: "Pista")
        case .album: String(localized: "Álbum")
        }
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                Text(purchase.purchasedAt.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Text(purchase.price.formatted)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: String, detail: String, showsChevron: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white)
            Spacer()
            Text(detail)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .contentShape(Rectangle())
    }
}

#Preview {
    AccountView(
        viewModel: AccountViewModel(auth: SampleAuthRepository(), billing: SampleBillingRepository()),
        onOpenSubscription: {},
        onSignOut: {}
    )
    .preferredColorScheme(.dark)
}
