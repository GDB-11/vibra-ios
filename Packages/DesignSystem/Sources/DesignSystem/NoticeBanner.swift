import SwiftUI

/// Aviso con texto y botón para cerrarlo. `isError` lo pinta como fallo; si no, como información.
public struct NoticeBanner: View {
    private let text: String
    private let isError: Bool
    private let onDismiss: () -> Void

    public init(_ text: String, isError: Bool, onDismiss: @escaping () -> Void) {
        self.text = text
        self.isError = isError
        self.onDismiss = onDismiss
    }

    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .accessibilityHidden(true)
            Text(text)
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
        .foregroundStyle(isError ? Theme.error : .white)
        .padding(12)
        .aeroCard(.subtle, cornerRadius: 14)
        .accessibilityElement(children: .contain)
    }
}

#Preview {
    VStack {
        NoticeBanner("Compra cancelada.", isError: false) {}
        NoticeBanner("Ya tienes este contenido.", isError: true) {}
    }
    .padding()
    .background { AeroBackground() }
    .preferredColorScheme(.dark)
}
