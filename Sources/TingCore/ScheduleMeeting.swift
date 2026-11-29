import Foundation

public enum ScheduleMeetingPlatform: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case googleMeet, zoom, microsoftTeams, webex, jitsi, whereby, around, slack
    case goToMeeting, ringCentral, amazonChime, dialpad, blueJeans, demodesk, livestorm, butter, gather, trueConf

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .googleMeet: "Google Meet"
        case .zoom: "Zoom"
        case .microsoftTeams: "Microsoft Teams"
        case .webex: "Webex"
        case .jitsi: "Jitsi Meet"
        case .whereby: "Whereby"
        case .around: "Around"
        case .slack: "Slack Huddle"
        case .goToMeeting: "GoTo Meeting"
        case .ringCentral: "RingCentral"
        case .amazonChime: "Amazon Chime"
        case .dialpad: "Dialpad"
        case .blueJeans: "BlueJeans"
        case .demodesk: "Demodesk"
        case .livestorm: "Livestorm"
        case .butter: "Butter"
        case .gather: "Gather"
        case .trueConf: "TrueConf"
        }
    }

    /// Direct native-app deep link when supported by the platform for a web meeting URL.
    public func appURL(for url: URL) -> URL? {
        switch self {
        case .trueConf: Self.trueConfAppURL(for: url)
        default: nil
        }
    }

    private static let trueConfCIDAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-~")
    private static let trueConfForbiddenDelimiters = CharacterSet(charactersIn: "\\@#&=?/%")
        .union(.whitespacesAndNewlines)
        .union(.controlCharacters)

    private static func trueConfAppURL(for url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
        if let port = url.port, port != 80, port != 443 { return nil }
        if let query = url.query, !query.isEmpty { return nil }
        if let fragment = url.fragment, !fragment.isEmpty { return nil }
        guard let rawHost = url.host?.lowercased() else { return nil }
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !host.isEmpty,
              !host.contains(":"),
              host.rangeOfCharacter(from: trueConfForbiddenDelimiters) == nil else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 2, parts[parts.count - 2].lowercased() == "c" else { return nil }
        let cid = parts[parts.count - 1]
        guard !cid.isEmpty,
              cid.rangeOfCharacter(from: trueConfForbiddenDelimiters) == nil,
              let encodedCID = cid.addingPercentEncoding(withAllowedCharacters: trueConfCIDAllowed),
              !encodedCID.isEmpty else { return nil }
        let raw = "trueconf:%5Cc%5C\(encodedCID)@\(host)%23vcs&h=\(host)%23vcs%5C\(host)&templogin=1&autoclose=1"
        return URL(string: raw)
    }
}

/// Custom or self-hosted server domain mapped to a meeting platform.
public struct ScheduleMeetingHost: Identifiable, Equatable, Hashable, Sendable, Codable {
    public let host: String
    public let platform: ScheduleMeetingPlatform

    public var id: String { "\(platform.rawValue):\(host)" }

    public init?(host rawHost: String, platform: ScheduleMeetingPlatform) {
        guard let normalized = ScheduleSettings.normalizeHost(rawHost) else { return nil }
        self.host = normalized
        self.platform = platform
    }

    internal init(normalizedHost: String, platform: ScheduleMeetingPlatform) {
        self.host = normalizedHost
        self.platform = platform
    }

    private enum CodingKeys: String, CodingKey {
        case host, platform
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawHost = try container.decode(String.self, forKey: .host)
        guard let normalized = ScheduleSettings.normalizeHost(rawHost) else {
            throw DecodingError.dataCorruptedError(forKey: .host, in: container, debugDescription: "Invalid meeting host")
        }
        self.host = normalized
        self.platform = try container.decode(ScheduleMeetingPlatform.self, forKey: .platform)
    }
}

public struct ScheduleMeetingLink: Identifiable, Equatable, Sendable {
    public var url: URL
    public var platform: ScheduleMeetingPlatform
    public var id: String { url.absoluteString }

    /// Direct native-app deep link when supported by the platform.
    public var nativeAppURL: URL? { platform.appURL(for: url) }

    public init(url: URL, platform: ScheduleMeetingPlatform) {
        self.url = url
        self.platform = platform
    }
}

/// Finds the first known video-meeting URL. Raw event notes are inspected transiently and never retained.
public enum ScheduleMeetingDetector {
    private enum PathRule {
        case any
        case contains(String)
        case segmentPrefixes([String])

        func matches(path: String, allowSubpath: Bool) -> Bool {
            switch self {
            case .any:
                return true
            case .contains(let needle):
                return path.contains(needle)
            case .segmentPrefixes(let prefixes):
                let parts = path.split(separator: "/").map { $0.lowercased() }
                guard parts.count >= 2 else { return false }
                if prefixes.contains(parts[0]) && !parts[1].isEmpty { return true }
                guard allowSubpath else { return false }
                return zip(parts, parts.dropFirst()).contains { prefixes.contains($0.0) && !$0.1.isEmpty }
            }
        }
    }

    private struct PlatformRule {
        let platform: ScheduleMeetingPlatform
        var domains: [String] = []
        var exactDomains: [String] = []
        var hostLabel: String? = nil
        var schemes: [String] = []
        var pathRule: PathRule = .any

        func matchesHost(_ host: String) -> Bool {
            if exactDomains.contains(host) { return true }
            if domains.contains(where: { hostMatches(host, $0) }) { return true }
            if let hostLabel, host.split(separator: ".").contains(Substring(hostLabel)) { return true }
            return false
        }
    }

    private static let rules: [PlatformRule] = [
        PlatformRule(platform: .googleMeet, domains: ["meet.google.com"]),
        PlatformRule(platform: .zoom, domains: ["zoom.us", "zoom.com", "zoomgov.com"]),
        PlatformRule(platform: .microsoftTeams, domains: ["teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft"]),
        PlatformRule(platform: .microsoftTeams, exactDomains: ["aka.ms"], pathRule: .contains("jointeamsmeeting")),
        PlatformRule(platform: .webex, domains: ["webex.com", "webexgov.com", "wbx2.com"]),
        PlatformRule(platform: .jitsi, domains: ["meet.jit.si", "8x8.vc", "jitsi.net"]),
        PlatformRule(platform: .whereby, domains: ["whereby.com"]),
        PlatformRule(platform: .around, domains: ["around.co"]),
        PlatformRule(platform: .slack, domains: ["app.slack.com", "slack.com"], pathRule: .contains("/huddle")),
        PlatformRule(platform: .goToMeeting, domains: ["gotomeeting.com", "goto.com"]),
        PlatformRule(platform: .ringCentral, domains: ["ringcentral.com"]),
        PlatformRule(platform: .amazonChime, domains: ["chime.aws"]),
        PlatformRule(platform: .dialpad, domains: ["dialpad.com"]),
        PlatformRule(platform: .blueJeans, domains: ["bluejeans.com"]),
        PlatformRule(platform: .demodesk, domains: ["demodesk.com"]),
        PlatformRule(platform: .livestorm, domains: ["livestorm.co"]),
        PlatformRule(platform: .butter, domains: ["butter.us"]),
        PlatformRule(platform: .gather, domains: ["gather.town"]),
        PlatformRule(platform: .trueConf, domains: ["trueconf.com", "trueconf.ru", "trueconf.online", "trueconf.net"],
                     hostLabel: "trueconf", schemes: ["trueconf"], pathRule: .segmentPrefixes(["c", "webrtc"])),
    ]

    private static let customSchemes: [String: ScheduleMeetingPlatform] = {
        var map: [String: ScheduleMeetingPlatform] = [:]
        for rule in rules {
            for scheme in rule.schemes { map[scheme.lowercased()] = rule.platform }
        }
        return map
    }()

    private static let customSchemeRegex: NSRegularExpression? = {
        let joined = customSchemes.keys.sorted().map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        guard !joined.isEmpty else { return nil }
        return try? NSRegularExpression(pattern: #"(?i)\b(?:"# + joined + #"):[^\s<>()\[\]"']+"#)
    }()

    public static func find(eventURL: URL?, location: String?, notes: String?,
                            meetingHosts: [ScheduleMeetingHost] = []) -> ScheduleMeetingLink? {
        let texts = [location, notes].compactMap { $0 }
        let candidates = ([eventURL].compactMap { $0 }) + texts.flatMap(links(in:))
        for url in candidates {
            if let platform = platform(for: url, meetingHosts: meetingHosts) {
                return ScheduleMeetingLink(url: url, platform: platform)
            }
        }
        return nil
    }

    public static func platform(for url: URL, meetingHosts: [ScheduleMeetingHost] = []) -> ScheduleMeetingPlatform? {
        let scheme = url.scheme?.lowercased() ?? ""
        if let schemePlatform = customSchemes[scheme] {
            return isValidCustomSchemeURL(url, scheme: scheme) ? schemePlatform : nil
        }
        guard ["http", "https"].contains(scheme),
              let host = url.host?.lowercased() else { return nil }
        let path = url.path.lowercased()
        if let matched = rules.first(where: { $0.matchesHost(host) && $0.pathRule.matches(path: path, allowSubpath: false) }) {
            return matched.platform
        }
        for entry in meetingHosts.sorted(by: { $0.host.count > $1.host.count }) where hostMatches(host, entry.host) {
            let pathRule = rules.first { $0.platform == entry.platform }?.pathRule ?? .any
            if pathRule.matches(path: path, allowSubpath: true) {
                return entry.platform
            }
        }
        return nil
    }

    private static func links(in text: String) -> [URL] {
        var found: [(Int, URL)] = []
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for match in detector.matches(in: text, options: [], range: range) {
                if let url = match.url { found.append((match.range.location, url)) }
            }
        }
        if let regex = customSchemeRegex {
            let trailing = CharacterSet(charactersIn: ".,;:!?)]}>")
            for match in regex.matches(in: text, options: [], range: range) {
                guard let swiftRange = Range(match.range, in: text) else { continue }
                let raw = String(text[swiftRange]).trimmingCharacters(in: trailing)
                if let url = parseCustomSchemeURL(raw) {
                    found.append((match.range.location, url))
                }
            }
        }
        found.sort { $0.0 < $1.0 }
        return found.map(\.1)
    }

    private static func parseCustomSchemeURL(_ raw: String) -> URL? {
        if let url = URL(string: raw) { return url }
        let escaped = raw.replacingOccurrences(of: "\\", with: "%5C")
        return URL(string: escaped)
    }

    private static func isValidCustomSchemeURL(_ url: URL, scheme: String) -> Bool {
        let raw = url.absoluteString
        let prefix = "\(scheme):"
        guard raw.lowercased().hasPrefix(prefix) else { return false }
        let rest = raw.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: "/ \t\r\n"))
        return !rest.isEmpty && !rest.lowercased().hasPrefix("login=")
    }

    private static func hostMatches(_ host: String, _ domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }
}
