import DesignSystem
import Domain
import SwiftUI

/// Búsqueda de artistas, álbumes y canciones (VIBR2-1197).
public struct SearchView: View {
    /// Lo que obliga a revisar la búsqueda: el texto y los derechos.
    private struct Trigger: Equatable {
        let query: String
        let entitlements: Entitlements?
    }

    @State private var viewModel: SearchViewModel
    private let onSelectTrack: (Track) -> Void
    private let onSelectAlbum: (Album) -> Void
    private let onSelectArtist: (Artist) -> Void

    public init(
        viewModel: SearchViewModel,
        onSelectTrack: @escaping (Track) -> Void,
        onSelectAlbum: @escaping (Album) -> Void,
        onSelectArtist: @escaping (Artist) -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectTrack = onSelectTrack
        self.onSelectAlbum = onSelectAlbum
        self.onSelectArtist = onSelectArtist
    }

    public var body: some View {
        VStack(spacing: 12) {
            AeroTextField(
                String(localized: "Artistas, álbumes o canciones"),
                text: $viewModel.query,
                isCapsule: true
            )
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit {
                Task { await viewModel.search() }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            content
                .frame(maxHeight: .infinity)
        }
        .background { AeroBackground() }
        .task(id: Trigger(query: viewModel.query, entitlements: viewModel.currentEntitlements)) {
            await viewModel.update()
        }
    }

    @ViewBuilder
    private var content: some View {
        if case .idle = viewModel.state {
            EmptyStateView(String(localized: "Escribe al menos 2 letras para buscar artistas, álbumes o canciones."))
                .frame(maxHeight: .infinity, alignment: .top)
        } else {
            AsyncContentView(
                value: viewModel.state.value,
                hasFailed: viewModel.state.hasFailed,
                errorMessage: viewModel.loadErrorMessage
            ) {
                await viewModel.search()
            } content: { results in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if results.isEmpty {
                            EmptyStateView(String(localized: "Sin resultados para \"\(viewModel.searchedQuery)\""))
                        } else {
                            sections(results)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
    }

    @ViewBuilder
    private func sections(_ results: SearchResults) -> some View {
        if !results.artists.isEmpty {
            SectionTitle(String(localized: "Artistas"))
                .padding(.top, 8)
            ForEach(results.artists) { artist in
                SearchResultRow(
                    imageURL: artist.images.url(minWidth: 300),
                    hue: artist.artworkHue,
                    isCircular: true,
                    initials: artist.initials,
                    title: artist.name
                ) {
                    onSelectArtist(artist)
                }
            }
        }
        if !results.albums.isEmpty {
            SectionTitle(String(localized: "Álbumes"))
                .padding(.top, 8)
            ForEach(results.albums) { album in
                SearchResultRow(
                    imageURL: album.covers.url(minWidth: 300),
                    hue: album.artworkHue,
                    title: album.title,
                    subtitle: album.artistName,
                    isLocked: album.isLocked
                ) {
                    onSelectAlbum(album)
                }
            }
        }
        if !results.tracks.isEmpty {
            SectionTitle(String(localized: "Canciones"))
                .padding(.top, 8)
            ForEach(results.tracks) { track in
                TrackRow(
                    leading: .cover(url: track.coverURL, hue: track.artworkHue),
                    title: track.title,
                    subtitle: "\(track.artistName) · \(track.albumTitle)",
                    isLocked: track.isLocked,
                    trackID: track.id
                ) {
                    onSelectTrack(track)
                }
            }
        }
    }
}

/// Fila de un artista o un álbum: abre su pantalla.
private struct SearchResultRow: View {
    let imageURL: URL?
    let hue: Int
    var isCircular = false
    var initials: String?
    let title: String
    var subtitle: String?
    var isLocked = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CoverArtView(url: imageURL, hue: hue, cornerRadius: isCircular ? 22 : 9, initials: initials)
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Theme.tertiaryText)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .accessibilityLabel(String(localized: "Bloqueado"))
                }
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(Theme.tertiaryText)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview("Resultados") {
    let viewModel = SearchViewModel(repository: SampleSearchRepository())
    viewModel.query = "the"
    return SearchView(viewModel: viewModel, onSelectTrack: { _ in }, onSelectAlbum: { _ in }, onSelectArtist: { _ in })
        .preferredColorScheme(.dark)
}

#Preview("Sin resultados") {
    let viewModel = SearchViewModel(repository: SampleSearchRepository(isEmpty: true))
    viewModel.query = "nada"
    return SearchView(viewModel: viewModel, onSelectTrack: { _ in }, onSelectAlbum: { _ in }, onSelectArtist: { _ in })
        .preferredColorScheme(.dark)
}

#Preview("Inicial") {
    SearchView(
        viewModel: SearchViewModel(repository: SampleSearchRepository()),
        onSelectTrack: { _ in },
        onSelectAlbum: { _ in },
        onSelectArtist: { _ in }
    )
    .preferredColorScheme(.dark)
}
