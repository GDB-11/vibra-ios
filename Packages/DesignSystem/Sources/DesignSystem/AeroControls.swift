import SwiftUI

/// Opción de un control segmentado.
public struct AeroSegment<Value: Hashable>: Identifiable {
    public let value: Value
    public let title: String

    public var id: Value { value }

    public init(_ value: Value, title: String) {
        self.value = value
        self.title = title
    }
}

public struct AeroSegmentedControl<Value: Hashable>: View {
    private let segments: [AeroSegment<Value>]
    @Binding private var selection: Value

    public init(segments: [AeroSegment<Value>], selection: Binding<Value>) {
        self.segments = segments
        _selection = selection
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(segments) { segment in
                let isSelected = segment.value == selection
                Button {
                    selection = segment.value
                } label: {
                    Text(segment.title)
                        .font(.subheadline.weight(isSelected ? .bold : .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isSelected ? Theme.navy : Theme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.highlight)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.shadow.opacity(0.3), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

/// Campo de texto claro sobre cristal.
public struct AeroTextField: View {
    private let placeholder: String
    private let isSecure: Bool
    private let isCapsule: Bool
    @Binding private var text: String

    public init(_ placeholder: String, text: Binding<String>, isSecure: Bool = false, isCapsule: Bool = false) {
        self.placeholder = placeholder
        self.isSecure = isSecure
        self.isCapsule = isCapsule
        _text = text
    }

    public var body: some View {
        let shape = isCapsule
            ? AnyShape(Capsule())
            : AnyShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        let prompt: Text = Text(placeholder).foregroundStyle(Theme.navy.opacity(0.6))

        Group {
            if isSecure {
                SecureField(placeholder, text: $text, prompt: prompt)
            } else {
                TextField(placeholder, text: $text, prompt: prompt)
            }
        }
        .foregroundStyle(Theme.navy)
        .tint(Theme.rim)
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .aeroGlass(.light, in: shape)
    }
}

/// Barra de avance de solo lectura.
public struct ProgressTrack: View {
    private let progress: Double
    private let height: CGFloat

    public init(progress: Double, height: CGFloat = 6) {
        self.progress = progress
        self.height = height
    }

    public var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule()
                    .fill(LinearGradient(colors: [Theme.ice, Theme.sky], startPoint: .leading, endPoint: .trailing))
                    .frame(width: proxy.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Avance de la canción"))
        .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
    }
}

/// Barra de avance que se puede arrastrar o tocar.
///
/// No guarda la posición: informa del punto bajo el dedo (de 0 a 1) y pinta el `progress` que recibe.
public struct AeroScrubber: View {
    private let progress: Double
    private let accessibilityValue: String
    private let onScrub: (Double) -> Void
    private let onCommit: () -> Void
    private let onCancel: () -> Void
    private let onIncrement: () -> Void
    private let onDecrement: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @GestureState private var isDragging = false

    private let trackHeight: CGFloat = 6
    private let thumbSize: CGFloat = 18
    /// Área táctil mínima recomendada por Apple.
    private let touchHeight: CGFloat = 44

    public init(
        progress: Double,
        accessibilityValue: String,
        onScrub: @escaping (Double) -> Void,
        onCommit: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        onIncrement: @escaping () -> Void,
        onDecrement: @escaping () -> Void
    ) {
        self.progress = progress
        self.accessibilityValue = accessibilityValue
        self.onScrub = onScrub
        self.onCommit = onCommit
        self.onCancel = onCancel
        self.onIncrement = onIncrement
        self.onDecrement = onDecrement
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let filled = width * min(max(progress, 0), 1)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.22))
                    .frame(height: trackHeight)
                Capsule()
                    .fill(LinearGradient(colors: [Theme.ice, Theme.sky], startPoint: .leading, endPoint: .trailing))
                    .frame(width: filled, height: trackHeight)
                if isEnabled {
                    Circle()
                        .fill(LinearGradient(colors: [.white, Theme.ice, Theme.sky], startPoint: .top, endPoint: .bottom))
                        .overlay { Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1) }
                        .shadow(color: Theme.shadow.opacity(0.5), radius: 4, y: 2)
                        .frame(width: thumbSize, height: thumbSize)
                        .scaleEffect(isDragging ? 1.25 : 1)
                        .animation(.snappy(duration: 0.15), value: isDragging)
                        .offset(x: min(max(filled - thumbSize / 2, 0), max(width - thumbSize, 0)))
                }
            }
            .frame(width: width, height: touchHeight)
            .contentShape(Rectangle())
            // Sin distancia mínima, un toque también es un salto.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isDragging) { _, state, _ in state = true }
                    .onChanged { value in
                        guard width > 0 else { return }
                        onScrub(value.location.x / width)
                    }
                    .onEnded { value in
                        guard width > 0 else { return }
                        onScrub(value.location.x / width)
                        onCommit()
                    },
                isEnabled: isEnabled
            )
        }
        .frame(height: touchHeight)
        .opacity(isEnabled ? 1 : 0.5)
        // Si el sistema cancela el gesto no llega `onEnded`; tras un final normal no hace nada.
        .onChange(of: isDragging) { _, dragging in
            if !dragging { onCancel() }
        }
        .onDisappear(perform: onCancel)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Avance de la canción"))
        .accessibilityValue(accessibilityValue)
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment: onIncrement()
            case .decrement: onDecrement()
            @unknown default: break
            }
        }
    }
}
