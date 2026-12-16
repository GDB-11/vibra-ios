import SwiftUI

/// Botones «Reproducir» y «Aleatorio» de un álbum, una lista o una sección de la Biblioteca.
public struct PlayShuffleButtons: View {
    private let isLoading: Bool
    private let onPlay: () -> Void
    private let onShuffle: () -> Void

    public init(isLoading: Bool = false, onPlay: @escaping () -> Void, onShuffle: @escaping () -> Void) {
        self.isLoading = isLoading
        self.onPlay = onPlay
        self.onShuffle = onShuffle
    }

    public var body: some View {
        HStack(spacing: 10) {
            Button(action: onPlay) {
                label(String(localized: "Reproducir"), systemImage: "play.fill")
            }
            .buttonStyle(AeroPrimaryButtonStyle())

            Button(action: onShuffle) {
                label(String(localized: "Aleatorio"), systemImage: "shuffle")
            }
            .buttonStyle(AeroSecondaryButtonStyle())
        }
        .disabled(isLoading)
        .opacity(isLoading ? 0.5 : 1)
        .overlay {
            if isLoading {
                ProgressView()
                    .tint(.white)
            }
        }
    }

    private func label(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
    }
}

#Preview {
    VStack(spacing: 20) {
        PlayShuffleButtons(onPlay: {}, onShuffle: {})
        PlayShuffleButtons(isLoading: true, onPlay: {}, onShuffle: {})
    }
    .padding()
    .background { AeroBackground() }
    .preferredColorScheme(.dark)
}
