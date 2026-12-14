import DesignSystem
import Domain
import SwiftUI

/// Pinta una `PagedList`: carga, error, vacío y páginas siguientes al llegar al final.
struct PagedListView<Item: Identifiable & Sendable, Header: View, Row: View>: View {
    let list: PagedList<Item>
    let emptyMessage: String
    /// Botón bajo el mensaje de lista vacía.
    var emptyAction: (title: String, perform: () -> Void)? = nil
    @ViewBuilder let header: () -> Header
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        AsyncContentView(
            value: list.state.value,
            hasFailed: list.state.hasFailed,
            errorMessage: list.loadError?.libraryMessage
        ) {
            await list.load()
        } content: { items in
            ScrollView {
                LazyVStack(spacing: 10) {
                    header()

                    // La recarga falló, pero se conserva lo que ya se veía.
                    if let message = list.loadError?.libraryMessage {
                        RetryMessage(message: message) { await list.load() }
                    }

                    ForEach(items) { item in
                        row(item)
                    }

                    // Una página puede llegar vacía y aun así tener más.
                    if items.isEmpty && list.nextCursor == nil {
                        EmptyStateView(emptyMessage)
                        if let emptyAction {
                            Button(emptyAction.title, action: emptyAction.perform)
                                .buttonStyle(AeroSecondaryButtonStyle())
                        }
                    }

                    if let message = list.nextPageError?.libraryMessage {
                        RetryMessage(message: message) { await list.loadNextPage() }
                    } else if let cursor = list.nextCursor {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity)
                            .task(id: cursor) { await list.loadNextPage() }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
            }
            .refreshable { await list.load() }
        }
    }
}
