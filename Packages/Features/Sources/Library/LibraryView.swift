import DesignSystem
import SwiftUI

/// Menú de la Biblioteca: cada fila abre su sección en otra pantalla.
public struct LibraryView: View {
    private let onSelectSection: (LibraryViewModel.Section) -> Void

    public init(onSelectSection: @escaping (LibraryViewModel.Section) -> Void) {
        self.onSelectSection = onSelectSection
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text(String(localized: "Biblioteca"))
                    .font(.title.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 6)
                    .accessibilityAddTraits(.isHeader)

                ForEach(LibraryViewModel.Section.allCases, id: \.self) { section in
                    row(section)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .background { AeroBackground() }
    }

    private func row(_ section: LibraryViewModel.Section) -> some View {
        Button {
            onSelectSection(section)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: section.systemImage)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                Text(section.title)
                    .font(.callout.bold())
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(Theme.tertiaryText)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .aeroCard(.subtle, cornerRadius: 16)
    }
}

extension LibraryViewModel.Section {
    var title: String {
        switch self {
        case .playlists: String(localized: "Listas")
        case .likes: String(localized: "Me gusta")
        case .history: String(localized: "Historial")
        case .purchases: String(localized: "Compras")
        case .downloads: String(localized: "Descargas")
        }
    }

    var systemImage: String {
        switch self {
        case .playlists: "music.note.list"
        case .likes: "heart.fill"
        case .history: "clock"
        case .purchases: "bag"
        case .downloads: "arrow.down.circle"
        }
    }
}

#Preview("Menú") {
    LibraryView(onSelectSection: { _ in })
        .preferredColorScheme(.dark)
}
