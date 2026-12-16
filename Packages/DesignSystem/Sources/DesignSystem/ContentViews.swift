import Foundation
import SwiftUI

/// Portada provisional a rayas mientras no haya imágenes reales.
public struct CoverArtPlaceholder: View {
    private let hue: Int
    private let cornerRadius: CGFloat
    private let caption: String?

    public init(hue: Int, cornerRadius: CGFloat = 14, caption: String? = nil) {
        self.hue = hue
        self.cornerRadius = cornerRadius
        self.caption = caption
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        shape
            .fill(LinearGradient(stops: stripes, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if let caption {
                    ZStack {
                        Theme.shadow.opacity(0.4)
                        Text(caption)
                            .font(.caption2.monospaced())
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(8)
                    }
                    .clipShape(shape)
                }
            }
            .overlay { shape.stroke(.white.opacity(0.32), lineWidth: 1) }
            .accessibilityHidden(true)
    }

    private var stripes: [Gradient.Stop] {
        let light = Color(hue: hue, saturationHSL: 0.55, lightness: 0.6)
        let dark = Color(hue: hue, saturationHSL: 0.45, lightness: 0.39)
        let count = 10
        return (0..<count).flatMap { index in
            let color = index.isMultiple(of: 2) ? light : dark
            return [
                Gradient.Stop(color: color, location: Double(index) / Double(count)),
                Gradient.Stop(color: color, location: Double(index + 1) / Double(count))
            ]
        }
    }
}

/// Portada remota. Mientras carga, si falla o si no hay URL, se ve la provisional,
/// con las iniciales si se indican.
public struct CoverArtView: View {
    private let url: URL?
    private let hue: Int
    private let cornerRadius: CGFloat
    private let caption: String?
    private let initials: String?
    /// Reintentos de la descarga actual. Cambiarlo crea un `AsyncImage` nuevo.
    @State private var attempt = 0

    private static let maxRetries = 3

    public init(url: URL?, hue: Int, cornerRadius: CGFloat = 14, caption: String? = nil, initials: String? = nil) {
        self.url = url
        self.hue = hue
        self.cornerRadius = cornerRadius
        self.caption = caption
        self.initials = initials
    }

    public var body: some View {
        CoverArtPlaceholder(hue: hue, cornerRadius: cornerRadius, caption: caption)
            .overlay {
                if let initials {
                    GeometryReader { proxy in
                        Text(initials)
                            .font(.system(size: proxy.size.width * 0.34, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(color: Theme.shadow.opacity(0.6), radius: 3, y: 1)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                    .accessibilityHidden(true)
                }
            }
            .overlay {
                if let url {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image
                                .resizable()
                                .scaledToFill()
                        } else if phase.error != nil {
                            // `AsyncImage` no reintenta solo, y una fila que cambia mientras no se ve
                            // puede quedarse con la descarga fallida o cancelada.
                            Color.clear.task { await retry() }
                        } else {
                            Color.clear
                        }
                    }
                    .id(attempt)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .accessibilityHidden(true)
                }
            }
            .onChange(of: url) { attempt = 0 }
    }

    private func retry() async {
        guard attempt < Self.maxRetries else { return }
        // La espera se cancela si la vista deja de verse.
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        attempt += 1
    }
}

/// Estado de la descarga de una canción, tal como lo pinta una fila.
public enum TrackDownloadStatus: Equatable, Sendable {
    case downloading(progress: Double)
    case ready
    case locked
    case failed
}

/// Acciones de una canción en las listas. La app las pone en el entorno; sin ellas no se muestran.
public struct TrackActions {
    let isLiked: @MainActor (_ trackID: String) -> Bool
    let toggleLike: @MainActor (_ trackID: String) -> Void
    let addToPlaylist: @MainActor (_ trackID: String, _ title: String) -> Void
    let downloadStatus: @MainActor (_ trackID: String) -> TrackDownloadStatus?
    let download: @MainActor (_ trackID: String) -> Void
    let removeDownload: @MainActor (_ trackID: String) -> Void

    public init(
        isLiked: @escaping @MainActor (_ trackID: String) -> Bool,
        toggleLike: @escaping @MainActor (_ trackID: String) -> Void,
        addToPlaylist: @escaping @MainActor (_ trackID: String, _ title: String) -> Void,
        downloadStatus: @escaping @MainActor (_ trackID: String) -> TrackDownloadStatus?,
        download: @escaping @MainActor (_ trackID: String) -> Void,
        removeDownload: @escaping @MainActor (_ trackID: String) -> Void
    ) {
        self.isLiked = isLiked
        self.toggleLike = toggleLike
        self.addToPlaylist = addToPlaylist
        self.downloadStatus = downloadStatus
        self.download = download
        self.removeDownload = removeDownload
    }
}

public extension EnvironmentValues {
    @Entry var trackActions: TrackActions? = nil
}

/// Fila de una canción: portada o número, textos, candado, duración, me gusta y menú.
public struct TrackRow: View {
    public enum Leading {
        case artwork(hue: Int)
        case cover(url: URL?, hue: Int)
        case number(Int)
    }

    private let leading: Leading
    private let title: String
    private let subtitle: String?
    private let duration: String?
    private let isLocked: Bool
    private let trackID: String?
    private let onRemoveFromPlaylist: (() -> Void)?
    private let action: () -> Void
    @Environment(\.trackActions) private var trackActions

    public init(
        leading: Leading,
        title: String,
        subtitle: String? = nil,
        duration: String? = nil,
        isLocked: Bool = false,
        trackID: String? = nil,
        onRemoveFromPlaylist: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.leading = leading
        self.title = title
        self.subtitle = subtitle
        self.duration = duration
        self.isLocked = isLocked
        self.trackID = trackID
        self.onRemoveFromPlaylist = onRemoveFromPlaylist
        self.action = action
    }

    public var body: some View {
        HStack(spacing: 0) {
            row
            if let trackID, let trackActions {
                accessories(trackID: trackID, actions: trackActions)
            }
        }
    }

    private var row: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                switch leading {
                case .artwork(let hue):
                    CoverArtPlaceholder(hue: hue, cornerRadius: 9)
                        .frame(width: 44, height: 44)
                case .cover(let url, let hue):
                    CoverArtView(url: url, hue: hue, cornerRadius: 9)
                        .frame(width: 44, height: 44)
                case .number(let number):
                    Text(number.formatted())
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.tertiaryText)
                        .frame(width: 24)
                }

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
                        .accessibilityLabel(String(localized: "Bloqueada"))
                }
                if let duration {
                    Text(duration)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Van fuera del botón de la fila para que tocarlos no reproduzca la canción.
    @ViewBuilder
    private func accessories(trackID: String, actions: TrackActions) -> some View {
        let isLiked = actions.isLiked(trackID)
        let status = actions.downloadStatus(trackID)

        if let status {
            downloadIndicator(status)
        }

        Button {
            actions.toggleLike(trackID)
        } label: {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(.footnote)
                .foregroundStyle(isLiked ? .white : Theme.tertiaryText)
                .frame(width: 34, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            isLiked ? String(localized: "Quitar de Me gusta") : String(localized: "Me gusta")
        )

        Menu {
            Button {
                actions.addToPlaylist(trackID, title)
            } label: {
                Label(String(localized: "Añadir a una lista"), systemImage: "text.badge.plus")
            }
            downloadMenuItem(trackID: trackID, status: status, actions: actions)
            if let onRemoveFromPlaylist {
                Divider()
                Button(role: .destructive, action: onRemoveFromPlaylist) {
                    Label(String(localized: "Quitar de esta lista"), systemImage: "minus.circle")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.footnote.bold())
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 34, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(String(localized: "Más opciones de \(title)"))
    }

    @ViewBuilder
    private func downloadIndicator(_ status: TrackDownloadStatus) -> some View {
        Group {
            switch status {
            case .downloading(let progress):
                ZStack {
                    Circle()
                        .stroke(Theme.tertiaryText.opacity(0.35), lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 16, height: 16)
                .accessibilityElement()
                .accessibilityLabel(String(localized: "Descargando"))
                .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
            case .ready:
                Image(systemName: "arrow.down.circle.fill")
                    .accessibilityLabel(String(localized: "Descargada"))
            case .locked:
                Image(systemName: "lock.circle")
                    .accessibilityLabel(String(localized: "Descarga bloqueada"))
            case .failed:
                Image(systemName: "exclamationmark.circle")
                    .accessibilityLabel(String(localized: "Falló la descarga"))
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.secondaryText)
        .frame(width: 24, height: 44)
    }

    @ViewBuilder
    private func downloadMenuItem(
        trackID: String,
        status: TrackDownloadStatus?,
        actions: TrackActions
    ) -> some View {
        switch status {
        case .downloading:
            Button(role: .destructive) {
                actions.removeDownload(trackID)
            } label: {
                Label(String(localized: "Cancelar descarga"), systemImage: "xmark.circle")
            }
        case .ready, .locked:
            Button(role: .destructive) {
                actions.removeDownload(trackID)
            } label: {
                Label(String(localized: "Quitar descarga"), systemImage: "trash")
            }
        case .failed, nil:
            // El candado lo pone el backend. Aun así, es él quien concede o niega la descarga.
            if !isLocked {
                Button {
                    actions.download(trackID)
                } label: {
                    Label(String(localized: "Descargar"), systemImage: "arrow.down.circle")
                }
            }
        }
    }
}

/// Título de sección.
public struct SectionTitle: View {
    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .font(.callout.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Mensaje centrado para listas vacías.
public struct EmptyStateView: View {
    private let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var body: some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(Theme.tertiaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
            .padding(.horizontal, 10)
    }
}

/// Muestra la carga, el error o el contenido de una pantalla.
public struct AsyncContentView<Value, Content: View>: View {
    private let value: Value?
    private let hasFailed: Bool
    private let errorMessage: String?
    private let retry: @MainActor () async -> Void
    private let content: (Value) -> Content

    public init(
        value: Value?,
        hasFailed: Bool,
        errorMessage: String? = nil,
        retry: @escaping @MainActor () async -> Void,
        @ViewBuilder content: @escaping (Value) -> Content
    ) {
        self.value = value
        self.hasFailed = hasFailed
        self.errorMessage = errorMessage
        self.retry = retry
        self.content = content
    }

    public var body: some View {
        if let value {
            content(value)
        } else if hasFailed {
            VStack(spacing: 14) {
                Text(errorMessage ?? String(localized: "No se pudo cargar el contenido."))
                    .font(.subheadline)
                    .foregroundStyle(Theme.error)
                    .multilineTextAlignment(.center)
                Button(String(localized: "Reintentar")) {
                    Task { await retry() }
                }
                .buttonStyle(AeroSecondaryButtonStyle())
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

#Preview("Error") {
    AsyncContentView(value: String?.none, hasFailed: true, retry: {}) { Text($0) }
        .background { AeroBackground() }
}

/// Fallo de un estante o de una página, con la opción de reintentar.
public struct RetryMessage: View {
    private let message: String
    private let retry: @MainActor () async -> Void

    public init(message: String, retry: @escaping @MainActor () async -> Void) {
        self.message = message
        self.retry = retry
    }

    public var body: some View {
        VStack(spacing: 10) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.error)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            Button(String(localized: "Reintentar")) {
                Task { await retry() }
            }
            .buttonStyle(AeroSecondaryButtonStyle())
        }
    }
}
