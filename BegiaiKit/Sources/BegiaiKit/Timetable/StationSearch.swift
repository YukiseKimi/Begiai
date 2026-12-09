import Foundation

/// Finds stations by what a rider types, without Lithuanian letters: “kaisiad” finds
/// “Kaišiadorys”.
public enum StationSearch {
    /// The indices of the names that hold the query, ignoring case and diacritics: names that
    /// start with it first, then the others. In each group the busier stations come first, by
    /// `calls` (the trips that call at each name), so “vil” gives Vilnius before Vilkaviškis;
    /// stations as busy as each other go in alphabetical order. A query of only spaces finds nothing.
    public static func matches(_ query: String, in names: [String], calls: [Int] = []) -> [Int] {
        matches(query, inFolded: names.map(fold), calls: calls)
    }

    /// Searches pre-folded station names, avoiding repeated case/diacritic folding on each keystroke.
    public static func matches(_ query: String, inFolded foldedNames: [String], calls: [Int] = []) -> [Int] {
        let wanted = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !wanted.isEmpty else { return [] }
        let found = foldedNames.indices.compactMap { index -> (index: Int, folded: String, prefix: Bool)? in
            let folded = foldedNames[index]
            guard folded.contains(wanted) else { return nil }
            return (index, folded, folded.hasPrefix(wanted))
        }
        let busy = { (index: Int) in calls.indices.contains(index) ? calls[index] : 0 }
        return found.sorted {
            ($0.prefix ? 0 : 1, -busy($0.index), $0.folded) < ($1.prefix ? 0 : 1, -busy($1.index), $1.folded)
        }.map(\.index)
    }

    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
