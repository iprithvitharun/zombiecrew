import Foundation

/// How well something matches what you typed or said in search (D49). Words can come in any order and
/// from different places: "storefront checkout" finds "Checkout copy" in Storefront.
public enum SearchMatch {
    /// Lower is closer. 0: words of the name start with it. 1: it's inside the name. 2: some of it is in
    /// `context`, such as the project or the last request. 3: the name has its letters in order, so "mpl"
    /// finds meal-planner. Nil: no match.
    public static func score(_ query: String, name: String, context: String = "") -> Int? {
        let words = words(in: query)
        guard !words.isEmpty else { return nil }
        let name = folded(name)
        let nameWords = self.words(in: name)
        if words.allSatisfy({ word in nameWords.contains { $0.hasPrefix(word) } }) { return 0 }
        if words.allSatisfy(name.contains) { return 1 }
        let all = name + " " + folded(context)
        if words.allSatisfy(all.contains) { return 2 }
        guard words.count == 1, words[0].count >= 3 else { return nil }
        var rest = Substring(words[0])
        for character in name where character == rest.first { rest = rest.dropFirst() }
        return rest.isEmpty ? 3 : nil
    }

    private static func words(in text: String) -> [String] {
        folded(text).split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}
