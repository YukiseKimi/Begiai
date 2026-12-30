import BegiaiKit
import SwiftUI

struct LineRow: View {
    /// The line's index in the timetable, which picks its colour.
    let line: Int
    let name: String
    let trainsNow: Int
    let starred: Bool
    @Binding var selection: PageSelection?

    var body: some View {
        HStack(spacing: 12) {
            Button {
                selection = .line(line)
            } label: {
                LineRowLabel(line: line, name: name, trainsNow: trainsNow)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityInputLabels([Text(verbatim: name)])
            .accessibilityHint(Text(.lineDetailHint))
            .accessibilityIdentifier(A11yID.Map.lineName)
            StarButton(kind: .line, name: name, starred: starred)
                .accessibilityIdentifier(A11yID.Map.lineStar)
        }
    }
}

private struct LineRowLabel: View {
    let line: Int
    let name: String
    let trainsNow: Int
    @Environment(\.linePalette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(palette.color(forLine: line))
                .frame(width: 5, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .font(.body.weight(.medium))
                Text(.lineTrainsNow(count: trainsNow))
                    .font(.subheadline)
                    .foregroundStyle(.quietText)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

#Preview {
    LineRow(line: 0, name: "Vilnius – Kaunas", trainsNow: 4, starred: true, selection: .constant(nil))
        .padding()
}
