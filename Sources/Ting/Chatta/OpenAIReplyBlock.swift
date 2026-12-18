import Foundation

enum OpenAIReplyBlock: Equatable {
    case prose(String)
    case heading(String, level: Int)
    case code(String)

    static func parse(_ message: String) -> [Self] {
        var blocks: [Self] = []
        var lines: [String] = []
        var fence: String?
        let normalized = message.replacingOccurrences(of: "\r\n", with: "\n")
        for line in normalized.components(separatedBy: "\n") {
            let marker = line.trimmingCharacters(in: .whitespaces)
            if let closing = fence {
                if marker.count >= closing.count, marker.allSatisfy({ $0 == closing.first }) {
                    blocks.append(.code(lines.joined(separator: "\n")))
                    lines.removeAll(keepingCapacity: true)
                    fence = nil
                } else {
                    lines.append(line)
                }
            } else if let character = marker.first, character == "`" || character == "~" {
                let opening = String(marker.prefix(while: { $0 == character }))
                guard opening.count >= 3 else {
                    lines.append(line)
                    continue
                }
                if !lines.isEmpty { blocks.append(.prose(lines.joined(separator: "\n"))) }
                lines.removeAll(keepingCapacity: true)
                fence = opening
            } else if marker.hasPrefix("#") {
                let level = marker.prefix(while: { $0 == "#" }).count
                let rest = marker.dropFirst(level)
                if (1...6).contains(level), rest.first == " " {
                    if !lines.isEmpty { blocks.append(.prose(lines.joined(separator: "\n"))) }
                    lines.removeAll(keepingCapacity: true)
                    blocks.append(.heading(String(rest.dropFirst()), level: level))
                } else {
                    lines.append(line)
                }
            } else {
                lines.append(line)
            }
        }

        if !lines.isEmpty {
            let content = lines.joined(separator: "\n")
            blocks.append(fence == nil ? .prose(content) : .code(content))
        }
        return blocks
    }
}
