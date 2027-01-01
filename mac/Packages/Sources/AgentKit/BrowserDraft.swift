import Foundation

/// A message a job's round leaves typed and unsent on a website the user has allowed (D67).
///
/// The round writes `draft("TEXT")` for the browser's JavaScript tool, and the app puts its own script in that place.
/// So nothing but that script runs: it types into an empty box on an allowed website, and presses nothing.
struct BrowserDraft: Equatable {
    let text: String
    /// Which box, by its name on the page, when there are several.
    let box: String?

    /// Whether this is meant to be one, however it's written.
    static func isMeant(_ script: String) -> Bool { script.prefixMatch(of: /\s*draft\s*\(/) != nil }

    init?(_ script: String) {
        guard let call = script.wholeMatch(of: /\s*draft\s*\(\s*("(?:[^"\\]|\\.)*")\s*(?:,\s*("(?:[^"\\]|\\.)*")\s*)?\)\s*;?\s*/.dotMatchesNewlines()),
            let text = Self.words(call.output.1), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        self.text = text
        box = call.output.2.flatMap(Self.words)
    }

    private static func words(_ json: Substring) -> String? {
        try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed) as? String
    }

    static let howTo = #"Write it as draft("TEXT"), or draft("TEXT", "NAME OF THE BOX") when the page has several: the text in double quotes, with \n for a new line and \" for a quote."#

    /// The only JavaScript a round can run before a yes. Everything in it that isn't fixed is a JSON string.
    func script(for sites: [String]) -> String {
        func json(_ value: Any) -> String {
            let data = (try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])) ?? Data("null".utf8)
            return String(decoding: data, as: UTF8.self).replacing("\u{2028}", with: "\\u2028").replacing("\u{2029}", with: "\\u2029")
        }
        return """
            (() => {
              const sites = \(json(sites)), text = \(json(text)), wanted = \(box.map(json) ?? "null");
              if (location.protocol !== 'https:' || !sites.includes(location.hostname))
                return 'Nothing was typed. The user allows drafts only on ' + sites.join(', ') + ', and this page is on ' + location.hostname + '.';
              const name = box => box.getAttribute('aria-label') || box.getAttribute('placeholder') || box.dataset.placeholder || '';
              // Only those someone can see: editors keep hidden ones of their own beside them, for pasting.
              const isSeen = box => {
                const place = box.getBoundingClientRect();
                return place.width > 20 && place.height > 8 && place.right > 0 && place.left < innerWidth && getComputedStyle(box).visibility !== 'hidden' && !box.closest('[aria-hidden="true"]');
              };
              const boxes = [...document.querySelectorAll('textarea, [contenteditable=""], [contenteditable="true"]')].filter(box =>
                !box.disabled && !box.readOnly && isSeen(box) && !box.parentElement.closest('[contenteditable=""], [contenteditable="true"]'));
              const found = wanted === null ? boxes : boxes.filter(box => name(box) === wanted);
              if (found.length !== 1)
                return 'Nothing was typed. ' + (found.length ? 'There are several boxes, so name one' : 'There is no such box') + '. On this page: ' + (boxes.map(box => JSON.stringify(name(box))).join(', ') || 'none') + '.';
              // Some websites make the quotes curly as they arrive.
              const box = found[0], said = () => (box.value ?? box.innerText).trim(), plain = words => words.replace(/\\s+/g, '').replace(/[“”]/g, '"').replace(/[‘’]/g, "'");
              // One that fills the page is a document, which others may see as it's typed.
              if (box.getBoundingClientRect().height > innerHeight / 2) return 'Nothing was typed. That box is a document, not a message.';
              if (said()) return 'Nothing was typed. Something is written there already, maybe by the user: ' + said().slice(0, 300);
              box.focus();
              if (document.activeElement !== box) return 'Nothing was typed. The page does not let that box be used now: something may be open over it.';
              document.execCommand('insertText', false, text);
              return plain(said()) === plain(text)
                ? 'The draft is in the box, unsent. Stay on this page for 15 seconds, so the website saves it.'
                : 'It did not go in as written. The box has: ' + said().slice(0, 300);
            })()
            """
    }
}
