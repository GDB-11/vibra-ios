import SwiftUI

/// Logotipo de Vibra: barras de ecualizador dentro de un cristal con destello.
public struct AeroLogo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShining = false

    private static let designSize: CGFloat = 108

    private let size: CGFloat
    private let showsShine: Bool

    public init(size: CGFloat = 108, showsShine: Bool = true) {
        self.size = size
        self.showsShine = showsShine
    }

    public var body: some View {
        let scale = size / Self.designSize
        let shape = RoundedRectangle(cornerRadius: 30 * scale, style: .continuous)

        HStack(spacing: 7 * scale) {
            ForEach(Array([30, 54, 40, 62, 24].enumerated()), id: \.offset) { _, height in
                Capsule()
                    .fill(Theme.orb)
                    .frame(width: 9 * scale, height: CGFloat(height) * scale)
            }
        }
        .frame(width: size, height: size)
        .overlay {
            // El destello está medido para el tamaño grande.
            if showsShine && !reduceMotion {
                Rectangle()
                    .fill(.white.opacity(0.4))
                    .frame(width: 44, height: 220)
                    .blur(radius: 6)
                    .rotationEffect(.degrees(8))
                    .offset(x: isShining ? 150 : -150)
                    .animation(.easeInOut(duration: 3.2).repeatForever(autoreverses: false), value: isShining)
                    .onAppear { isShining = true }
            }
        }
        .clipShape(shape)
        .aeroGlass(.prominent, in: shape)
        .accessibilityHidden(true)
    }
}

#Preview {
    AeroLogo()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AeroBackground() }
}
