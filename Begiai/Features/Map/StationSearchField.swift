import BegiaiKit
import SwiftUI

/// The field above the line filter that finds a station by name.
struct StationSearchField: View {
    @Bindable var query: StationQuery
    /// The map tab holds the focus: it raises the panel for the keyboard, and puts the keyboard
    /// away when the panel goes down. One FocusState, not a copy kept in step with it: two
    /// copies that set each other can disagree while the keyboard comes and goes, and then
    /// the field loses and takes back the keyboard, and the app does not settle.
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            // A field's own prompt keeps to one line and is cut at the field's edge, with no
            // “…”. This prompt wraps at large text sizes, and the field grows to hold it.
            Text(.mapSearch)
                .foregroundStyle(.quietText)
                .opacity(query.isEmpty ? 1 : 0)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
                .overlay {
                    // An empty prompt, so the field does not draw its label as a second prompt.
                    TextField(text: $query.text, prompt: Text(verbatim: "")) {
                        Text(.mapSearch)
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit {
                        focused.wrappedValue = false
                    }
                    .focused(focused)
                    .frame(maxHeight: .infinity)
                    // The prompt is empty, and VoiceOver does not read the field's label.
                    .accessibilityLabel(Text(.mapSearch))
                    .accessibilityIdentifier(A11yID.Map.search)
                }
            // Kept structurally present so typing does not insert or remove views in the field.
            Button {
                query.text = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(.mapSearchClear))
            .opacity(query.isEmpty ? 0 : 1)
            .allowsHitTesting(!query.isEmpty)
            .accessibilityHidden(query.isEmpty)
        }
        .padding(.leading, 12)
        // A capsule while the field is one line high; taller, its corners keep that radius.
        .background(.fill.tertiary, in: .rect(cornerRadius: 22))
    }
}

/// The stations whose names hold the search, in place of the lines; a tap opens a board.
struct StationResults: View {
    let names: [String]
    /// Pre-folded station names for diacritic-insensitive matching without per-keystroke folding.
    var foldedNames: [String]?
    /// The trips that call at each station, which put the busier stations first.
    var calls: [Int] = []
    let query: StationQuery

    var body: some View {
        let matched =
            if let foldedNames {
                StationSearch.matches(query.text, inFolded: foldedNames, calls: calls)
            } else {
                StationSearch.matches(query.text, in: names, calls: calls)
            }
        let found = matched.map { FoundStation(index: $0, name: names[$0]) }
        List {
            ForEach(found) { station in
                StationResultRow(station: station)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        // The note stays in place as the rider types, and shows only while nothing is found.
        .overlay {
            ContentUnavailableView(.mapSearchNone, systemImage: "magnifyingglass")
                .opacity(found.isEmpty ? 1 : 0)
                .allowsHitTesting(found.isEmpty)
                .accessibilityHidden(!found.isEmpty)
        }
    }
}

/// A station the search found.
private struct FoundStation: Identifiable {
    let index: Int
    let name: String

    var id: Int { index }
}

private struct StationResultRow: View {
    let station: FoundStation
    @Environment(\.openStation) private var openStation

    var body: some View {
        Button {
            openStation?(station.index)
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: station.name)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(.boardStationHint))
        .accessibilityIdentifier(A11yID.Map.searchResult)
    }
}

#Preview {
    @Previewable @State var query = StationQuery(text: "kai")
    @Previewable @FocusState var focused: Bool
    VStack {
        StationSearchField(query: query, focused: $focused)
            .padding(.horizontal)
        StationResults(
            names: ["Vilnius", "Kaišiadorys", "Kaunas"], query: query)
    }
}
