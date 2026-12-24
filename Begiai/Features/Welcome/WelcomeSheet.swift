import SwiftUI

private enum WelcomeStep: Int, CaseIterable, Hashable {
    case estimate
    case marks
    case follow

    var card: WelcomeCardText {
        switch self {
        case .estimate:
            WelcomeCardText(symbol: "clock.arrow.circlepath", title: .welcomeEstimateTitle, text: .welcomeEstimateText)
        case .marks:
            WelcomeCardText(symbol: "location.north.circle", title: .welcomeMarksTitle, text: .welcomeMarksText, showsMarkers: true)
        case .follow:
            WelcomeCardText(symbol: "hand.tap", title: .welcomeFollowTitle, text: .welcomeFollowText)
        }
    }

    var next: WelcomeStep? {
        WelcomeStep(rawValue: rawValue + 1)
    }
}

/// Three cards on the first launch: the trains are estimates, how to read one, and what a
/// tap does. About keeps the same facts for later.
struct WelcomeSheet: View {
    /// Start closes the sheet, which marks the welcome as seen.
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: WelcomeStep = .estimate
    /// The card whose title VoiceOver reads. It moves on with the shown card, also to a page
    /// that the TabView builds only as it shows it.
    @AccessibilityFocusState private var focusedStep: WelcomeStep?

    var body: some View {
        // The focus binding is the same for the sheet's life: the body takes it once and gives
        // it to each page, so no page reads the sheet.
        let focus = $focusedStep
        VStack(spacing: 24) {
            TabView(selection: $step) {
                ForEach(WelcomeStep.allCases, id: \.self) { item in
                    WelcomePage(card: item.card, step: item, shown: step == item, focusedStep: focus)
                        .tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            // VoiceOver reads the new card, not the Next button again.
            .onChange(of: step) { focusedStep = step }
            .sensoryFeedback(.selection, trigger: step)

            Button {
                if let next = step.next {
                    withAnimation(reduceMotion ? nil : .default) { step = next }
                } else {
                    dismiss()
                }
            } label: {
                Text(step.next != nil ? .welcomeNext : .welcomeStart)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 32)
            .padding(.bottom)
            .accessibilityIdentifier(A11yID.Welcome.next)
        }
    }
}

/// What one card says.
private struct WelcomeCardText {
    let symbol: String
    let title: LocalizedStringResource
    let text: LocalizedStringResource
    /// The card on how to read a train shows two train markers.
    var showsMarkers = false
}

/// One card: centred when it fits; it scrolls at large text sizes.
private struct WelcomePage: View {
    let card: WelcomeCardText
    let step: WelcomeStep
    /// True while this card is the one the sheet shows.
    let shown: Bool
    var focusedStep: AccessibilityFocusState<WelcomeStep?>.Binding

    var body: some View {
        ViewThatFits(in: .vertical) {
            WelcomeCard(card: card, step: step, shown: shown, focusedStep: focusedStep)
                .frame(maxHeight: .infinity)
            ScrollView {
                WelcomeCard(card: card, step: step, shown: shown, focusedStep: focusedStep)
            }
        }
    }
}

private struct WelcomeCard: View {
    let card: WelcomeCardText
    let step: WelcomeStep
    let shown: Bool
    /// The card whose title VoiceOver reads, which the sheet moves on.
    var focusedStep: AccessibilityFocusState<WelcomeStep?>.Binding

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: card.symbol)
                .font(.largeTitle.scaled(by: 1.65))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(card.title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(shown ? A11yID.Welcome.title : "")
                .accessibilityFocused(focusedStep, equals: step)
            if card.showsMarkers {
                HStack(spacing: 24) {
                    TrainCapsule(color: LinePalette().color(forLine: 0), heading: 90, destination: nil, atStation: false)
                    TrainCapsule(color: LinePalette().color(forLine: 3), heading: 270, destination: nil, atStation: true)
                }
                .padding(.vertical, 8)
                .accessibilityHidden(true)
            }
            Text(card.text)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
    }
}

#Preview {
    WelcomeSheet()
}
