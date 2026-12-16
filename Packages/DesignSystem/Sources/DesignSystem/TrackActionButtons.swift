import SwiftUI

/// «Añadir a una lista» y la descarga de una canción, como botones visibles (reproductor).
/// Usa las mismas acciones del entorno que `TrackRow`; sin ellas no se muestra.
public struct TrackActionButtons: View {
    private let trackID: String
    private let title: String
    private let canDownload: Bool
    @Environment(\.trackActions) private var trackActions

    public init(trackID: String, title: String, canDownload: Bool) {
        self.trackID = trackID
        self.title = title
        self.canDownload = canDownload
    }

    public var body: some View {
        if let trackActions {
            HStack(spacing: 12) {
                Button {
                    trackActions.addToPlaylist(trackID, title)
                } label: {
                    label(String(localized: "Añadir a una lista"), systemImage: "text.badge.plus")
                }
                .buttonStyle(.plain)

                download(trackActions)
            }
        }
    }

    /// Con una descarga en curso o terminada, borrar pide abrir antes un menú: un toque no basta.
    @ViewBuilder
    private func download(_ actions: TrackActions) -> some View {
        switch actions.downloadStatus(trackID) {
        case .downloading(let progress):
            removeMenu(
                actions,
                title: progress.formatted(.percent.precision(.fractionLength(0))),
                systemImage: "arrow.down.circle.dotted",
                action: String(localized: "Cancelar descarga"),
                actionImage: "xmark.circle"
            )
        case .ready:
            removeMenu(
                actions,
                title: String(localized: "Descargada"),
                systemImage: "arrow.down.circle.fill",
                action: String(localized: "Quitar descarga"),
                actionImage: "trash"
            )
        case .locked:
            removeMenu(
                actions,
                title: String(localized: "Descarga bloqueada"),
                systemImage: "lock.circle",
                action: String(localized: "Quitar descarga"),
                actionImage: "trash"
            )
        case .failed, nil:
            if canDownload {
                Button {
                    actions.download(trackID)
                } label: {
                    label(String(localized: "Descargar"), systemImage: "arrow.down.circle")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func removeMenu(
        _ actions: TrackActions,
        title: String,
        systemImage: String,
        action: String,
        actionImage: String
    ) -> some View {
        Menu {
            Button(role: .destructive) {
                actions.removeDownload(trackID)
            } label: {
                Label(action, systemImage: actionImage)
            }
        } label: {
            label(title, systemImage: systemImage)
        }
    }

    private func label(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .aeroCard(.subtle, cornerRadius: 22)
    }
}
