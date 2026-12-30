import BegiaiKit
import SwiftUI

enum PanelHeight: CaseIterable {
    case peek, half, full

    /// What VoiceOver says the panel's height is.
    var name: LocalizedStringResource {
        switch self {
        case .peek: .panelPeek
        case .half: .panelHalf
        case .full: .panelFull
        }
    }

    var taller: PanelHeight {
        switch self {
        case .peek: .half
        case .half, .full: .full
        }
    }

    var shorter: PanelHeight {
        switch self {
        case .full: .half
        case .half, .peek: .peek
        }
    }

    func points(in total: CGFloat, peek: CGFloat = 132) -> CGFloat {
        switch self {
        case .peek: min(peek, total * 0.4)
        case .half: total * 0.45
        case .full: total * 0.88
        }
    }
}

struct LinePanel<Header: View, Content: View>: View {
    @Binding var height: PanelHeight
    let total: CGFloat
    let peekHeight: CGFloat
    let header: Header
    let content: Content
    /// How far the finger has moved the panel. When the finger lifts, it goes back to 0 with the
    /// same spring as the new height, so the panel glides to its height and does not jump first.
    @GestureState(resetTransaction: Transaction(animation: .snappy)) private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    init(
        height: Binding<PanelHeight>, total: CGFloat, peekHeight: CGFloat = 132,
        @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content
    ) {
        _height = height
        self.total = total
        self.peekHeight = peekHeight
        self.header = header()
        self.content = content()
    }

    var body: some View {
        let shape = ConcentricRectangle(corners: .concentric(minimum: 28))
        VStack(spacing: 0) {
            Button(action: step) {
                Capsule()
                    .fill(.secondary)
                    .frame(width: 36, height: 5)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .gesture(resize)
            .accessibilityLabel(Text(.panelResize))
            .accessibilityValue(Text(height.name))
            // Swipe up or down with VoiceOver to make the panel taller or shorter.
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: height = height.taller
                case .decrement: height = height.shorter
                @unknown default: break
                }
            }
            .accessibilityIdentifier(A11yID.Map.panel)
            header
                .contentShape(.rect)
                .gesture(resize)
            content
                // Off the safe area's edge, which the panel stands on: a list that touches it
                // reaches past the panel, under the tab bar, where its rows are cut away unseen.
                .padding(.bottom, 8)
        }
        .frame(height: min(total, max(80, height.points(in: total, peek: peekHeight) - drag)), alignment: .top)
        // With Reduce Motion the panel lands at once when the finger lifts.
        .transaction(value: drag) { if reduceMotion { $0.animation = nil } }
        .frame(maxWidth: .infinity)
        // At the accessibility text sizes the panel is solid: the map's colours showing through
        // the glass change behind the words, and make large text harder to read.
        .background(typeSize.isAccessibilitySize ? Color(.systemBackground) : .clear)
        .clipShape(shape)
        .glassEffect(in: shape)
        .padding(.horizontal, 8)
        // With Reduce Motion the panel takes its new height at once, with no spring.
        .animation(reduceMotion ? nil : .snappy, value: height)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: height)
    }

    private var resize: some Gesture {
        // Measured on the screen: the handle moves with the panel, so in its own space the
        // finger would seem to stand still, and the panel would shake and go the wrong way.
        DragGesture(coordinateSpace: .global)
            .updating($drag) { value, state, _ in state = value.translation.height }
            .onEnded { value in
                let target = height.points(in: total, peek: peekHeight) - value.predictedEndTranslation.height
                height =
                    PanelHeight.allCases.min {
                        abs($0.points(in: total, peek: peekHeight) - target) < abs($1.points(in: total, peek: peekHeight) - target)
                    } ?? height
            }
    }

    private func step() {
        height =
            switch height {
            case .peek: .half
            case .half: .full
            case .full: .peek
            }
    }
}
