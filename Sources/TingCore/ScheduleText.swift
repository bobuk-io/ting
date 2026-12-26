import Foundation

/// Event text made fit to show.
public enum ScheduleText {
    /// A place on several lines as one: "Street 1, 50-000 Wrocław".
    public static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ","))) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// Notes or a place with their web and mail addresses as links. Any other kind of link stays plain text.
    public static func linked(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        for match in detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
            guard let url = match.url, ["http", "https", "mailto"].contains(url.scheme?.lowercased()),
                  let found = Range(match.range, in: text), let range = Range(found, in: result) else { continue }
            result[range].link = url
        }
        return result
    }
}
