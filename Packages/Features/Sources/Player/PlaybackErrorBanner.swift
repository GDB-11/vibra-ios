import DesignSystem
import Domain
import SwiftUI

/// Aviso de un fallo de reproducción. Los bloqueos no se muestran aquí: abren su propia hoja.
public struct PlaybackErrorBanner: View {
    private let issue: PlaybackIssue?
    private let onDismiss: () -> Void

    public init(issue: PlaybackIssue?, onDismiss: @escaping () -> Void) {
        self.issue = issue
        self.onDismiss = onDismiss
    }

    /// Sin fallo que avisar no ocupa espacio.
    public var body: some View {
        if let message = PlayerViewModel.failureMessage(for: issue) {
            banner(message)
        }
    }

    private func banner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.bold())
                    .padding(6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Cerrar aviso"))
        }
        .foregroundStyle(Theme.error)
        .padding(12)
        .aeroCard(.subtle, cornerRadius: 14)
    }
}

#Preview {
    VStack {
        if let track = SampleData.tracks.first {
            PlaybackErrorBanner(issue: .failed(track: track, reason: .offline), onDismiss: {})
        }
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { AeroBackground() }
    .preferredColorScheme(.dark)
}
