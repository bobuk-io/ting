import CoreAudio
import Foundation
import Testing
import TingCore
import TingWidga
@testable import ting_widgets

/// Devices and listeners in memory. No test here touches Core Audio.
private final class FakeAudio: WidgetAudioBackend, @unchecked Sendable {
    struct Device {
        var name: String
        var volume: Float?
        var muted: Bool?
    }
    struct Refused: Error {}

    private let lock = NSLock()
    private var devices: [AudioObjectID: Device]
    private var defaults: [WidgetAudioDirection: AudioObjectID]
    private var refused = Set<WidgetAudioProperty>()
    private var listeners: [Int: (property: WidgetAudioProperty, handler: @Sendable () -> Void)] = [:]
    private var registrations = 0
    private var history: [String] = []

    init() {
        devices = [1: Device(name: "Speakers", volume: 0.5, muted: false), 2: Device(name: "Microphone")]
        defaults = [.output: 1, .input: 2]
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    var active: [WidgetAudioProperty] { locked { listeners.values.map(\.property) } }
    var log: [String] { locked { history } }
    func registered(_ property: WidgetAudioProperty) -> Int { log.filter { $0 == "observe \(property)" }.count }

    func refuse(_ properties: Set<WidgetAudioProperty>) { locked { refused = properties } }
    func set(_ id: AudioObjectID, _ device: Device?) { locked { devices[id] = device } }
    func setDefault(_ direction: WidgetAudioDirection, _ id: AudioObjectID?) { locked { defaults[direction] = id } }
    func fire(_ property: WidgetAudioProperty) {
        let handlers = locked { listeners.values.filter { $0.property == property }.map(\.handler) }
        handlers.forEach { $0() }
    }

    func defaultDevice(_ direction: WidgetAudioDirection) -> AudioObjectID? {
        locked { history.append("read \(WidgetAudioProperty.defaultDevice(direction))"); return defaults[direction] }
    }
    func name(of device: AudioObjectID) -> String? {
        locked { history.append("read \(WidgetAudioProperty.name(device))"); return devices[device]?.name }
    }
    func volume(of device: AudioObjectID) -> Float? {
        locked { history.append("read \(WidgetAudioProperty.volume(device))"); return devices[device]?.volume }
    }
    func isMuted(_ device: AudioObjectID) -> Bool? {
        locked { history.append("read \(WidgetAudioProperty.mute(device))"); return devices[device]?.muted }
    }
    func observe(_ property: WidgetAudioProperty, handler: @escaping @Sendable () -> Void) throws -> @Sendable () -> Void {
        try locked {
            history.append("observe \(property)")
            guard !refused.contains(property) else { throw Refused() }
            registrations += 1
            let id = registrations
            listeners[id] = (property, handler)
            return { [weak self] in self?.locked { _ = self?.listeners.removeValue(forKey: id) } }
        }
    }
}

@MainActor @Suite struct WidgetAudioTests {
    /// What each block received.
    @MainActor private final class Inbox {
        var events: [String: [Result<Data, Error>]] = [:]
        func last(_ id: String) -> [String: Any]? {
            guard case .success(let data)? = events[id]?.last else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        func failed(_ id: String) -> Bool {
            if case .failure? = events[id]?.last { return true }
            return false
        }
        func count(_ id: String) -> Int { events[id]?.count ?? 0 }
    }

    /// Polls for at most five seconds, so a lost event fails the test instead of hanging it.
    private func wait(_ what: Comment, until condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition(), what)
    }

    private static func yaml(_ id: String = "audio", source: String = "", text: String = "{output}") -> String {
        """
        format: ting.widga.block/1
        id: \(id)
        description: Audio
        source:
          system: audio\(source)
        view:
          text: "\(text)"
        """
    }

    private func entry(_ id: String, source: String = "", text: String = "{output}") throws -> WidgetSession.Entry {
        .init(widget: try WidgetDefinition.parse(Self.yaml(id, source: source, text: text)), live: nil, approvalHash: "")
    }

    private func feed(_ audio: FakeAudio, _ inbox: Inbox) -> WidgetAudioFeed {
        WidgetAudioFeed(backend: audio) { id, event in inbox.events[id, default: []].append(event) }
    }

    // MARK: Definition and record

    @Test func validatesSource() throws {
        let source = try WidgetDefinition.parse(Self.yaml()).source
        #expect(source.isAudio && source.isStream && source.interval == nil)
        #expect(source.systemTitle?.name == "Audio")
        #expect(try WidgetDefinition.parse(Self.yaml(source: "\n  decode: json")).source.isAudio)
        for invalid in ["interval: 5s", "mode: stream", "bundleID: com.apple.mail", "decode: text"] {
            #expect(throws: YAMLError.self) { try WidgetDefinition.parse(Self.yaml(source: "\n  " + invalid)) }
        }
    }

    @Test func recordKeepsUnavailableFieldsAsNull() throws {
        let data = try JSONEncoder().encode(WidgetAudioState())
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(fields.keys) == ["output", "input", "volume", "muted", "hasVolume"])
        #expect(fields["volume"] is NSNull && fields["muted"] is NSNull)
        #expect(fields["hasVolume"] as? Bool == false)
        let widget = try WidgetDefinition.parse(Self.yaml(text: "{output}{input}{volume}{muted}"))
        #expect(try WidgetSnapshot(widget: widget, data: data).text == "")
    }

    @Test func volumeIsAWholePercentage() {
        #expect(WidgetAudioState.percent(0) == 0)
        #expect(WidgetAudioState.percent(0.504) == 50)
        #expect(WidgetAudioState.percent(0.996) == 100)
        #expect(WidgetAudioState.percent(-1) == 0)
        #expect(WidgetAudioState.percent(1.5) == 100)
        #expect(WidgetAudioState.percent(.nan) == nil)
    }

    @Test func exampleIsPlacedAndHidesMissingVolume() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/widgets/examples/audio")
        let catalog = WidgetCatalog.load(folder: folder, microIDs: [])
        #expect(catalog.issues.isEmpty)
        let entry = try #require(catalog.entries.first)
        #expect(entry.isPlaced)
        let widget = try #require(entry.definition)
        let display = try WidgetSnapshot(widget: widget, data: JSONEncoder().encode(WidgetAudioState(output: "Display")))
        #expect(display.children.map(\.style.hidden) == [false, true])
        let speakers = try WidgetSnapshot(widget: widget, data: JSONEncoder().encode(
            WidgetAudioState(output: "Speakers", volume: 40, muted: true)))
        #expect(speakers.children.map(\.text) == ["Speakers", "40%"])
    }

    // MARK: Monitor

    @Test func listensBeforeReadingAndPublishesOnlyChanges() async throws {
        let audio = FakeAudio(), inbox = Inbox()
        let feed = feed(audio, inbox)
        defer { feed.stop() }
        feed.reconcile([try entry("a")])
        try await wait("initial record") { inbox.count("a") == 1 }
        #expect(inbox.last("a")?["output"] as? String == "Speakers")
        #expect(inbox.last("a")?["input"] as? String == "Microphone")
        #expect(inbox.last("a")?["volume"] as? Int == 50)
        #expect(inbox.last("a")?["muted"] as? Bool == false)
        for property in [WidgetAudioProperty.defaultDevice(.output), .defaultDevice(.input),
                         .name(1), .volume(1), .mute(1), .name(2)] {
            let observed = try #require(audio.log.firstIndex(of: "observe \(property)"))
            let read = try #require(audio.log.firstIndex(of: "read \(property)"))
            #expect(observed < read)
        }

        // A notification without a change is read but not published.
        let reads = audio.log.count
        audio.fire(.volume(1))
        try await wait("second read") { audio.log.count > reads }
        audio.set(1, .init(name: "Speakers", volume: 0.75, muted: false))
        audio.fire(.volume(1))
        try await wait("volume") { inbox.last("a")?["volume"] as? Int == 75 }
        #expect(inbox.count("a") == 2)
        audio.set(1, .init(name: "Speakers", volume: 0.75, muted: true))
        audio.fire(.mute(1))
        try await wait("mute") { inbox.last("a")?["muted"] as? Bool == true }
        #expect(inbox.last("a")?["volume"] as? Int == 75)
        audio.set(2, .init(name: "Headset"))
        audio.fire(.name(2))
        try await wait("input name") { inbox.last("a")?["input"] as? String == "Headset" }
    }

    @Test func followsTheDefaultDevice() async throws {
        let audio = FakeAudio(), inbox = Inbox()
        let feed = feed(audio, inbox)
        defer { feed.stop() }
        feed.reconcile([try entry("a")])
        try await wait("initial record") { inbox.count("a") == 1 }

        // A display without volume and mute, whose listeners are refused as well.
        audio.set(3, .init(name: "Display"))
        audio.refuse([.volume(3), .mute(3)])
        audio.setDefault(.output, 3)
        audio.fire(.defaultDevice(.output))
        try await wait("display") { inbox.last("a")?["output"] as? String == "Display" }
        #expect(inbox.last("a")?["hasVolume"] as? Bool == false)
        #expect(inbox.last("a")?["muted"] is NSNull)
        #expect(!audio.active.contains(.volume(1)) && audio.active.contains(.name(3)))

        // The device goes away before the new default is announced, then no device is left.
        audio.set(3, nil)
        audio.fire(.name(3))
        try await wait("detached") { inbox.last("a")?["output"] is NSNull }
        audio.setDefault(.output, nil)
        audio.fire(.defaultDevice(.output))
        try await wait("no device listeners") { !audio.active.contains(.name(3)) }
        #expect(!inbox.failed("a"))

        audio.setDefault(.output, 1)
        audio.fire(.defaultDevice(.output))
        try await wait("speakers") { inbox.last("a")?["output"] as? String == "Speakers" }

        // The same ID gets new listeners, exactly one of each.
        let registered = audio.registered(.volume(1))
        audio.fire(.defaultDevice(.output))
        try await wait("bound again") { audio.registered(.volume(1)) == registered + 1 && audio.active.contains(.mute(1)) }
        #expect(audio.active.filter { $0 == .volume(1) }.count == 1)
    }

    @Test func registersAgainAfterTheAudioServiceRestarts() async throws {
        let audio = FakeAudio(), inbox = Inbox()
        let feed = feed(audio, inbox)
        defer { feed.stop() }
        feed.reconcile([try entry("a")])
        try await wait("initial record") { inbox.count("a") == 1 }
        let before = Set(audio.active)
        audio.set(1, .init(name: "Speakers", volume: 0.1, muted: false))
        audio.fire(.serviceRestarted)
        try await wait("new record") { inbox.last("a")?["volume"] as? Int == 10 }
        #expect(audio.registered(.serviceRestarted) == 2)
        #expect(Set(audio.active) == before && audio.active.count == before.count)
    }

    // MARK: Subscribers

    @Test func blocksShareOneMonitorUntilTheLastLeaves() async throws {
        let audio = FakeAudio(), inbox = Inbox()
        let feed = feed(audio, inbox)
        defer { feed.stop() }
        feed.reconcile([try entry("a")])
        try await wait("initial record") { inbox.count("a") == 1 }
        // A late subscriber gets the last record at once and the first one is not disturbed.
        feed.reconcile([try entry("a"), try entry("b")])
        #expect(inbox.count("a") == 1 && inbox.count("b") == 1)
        // The block binds its own data after an edit of the view alone.
        feed.reconcile([try entry("a", text: "{volume}"), try entry("b")])
        #expect(inbox.count("a") == 1)
        // An edited source has a new block under the same ID.
        feed.reconcile([try entry("a", source: "\n  decode: json"), try entry("b")])
        #expect(inbox.count("a") == 2 && inbox.count("b") == 1)
        feed.reconcile([try entry("b")])
        #expect(audio.registered(.serviceRestarted) == 1)
        #expect(!audio.active.isEmpty)

        feed.reconcile([])
        try await wait("listeners removed") { audio.active.isEmpty }
        audio.set(1, .init(name: "Speakers", volume: 0.2, muted: false))
        feed.reconcile([try entry("b")])
        try await wait("fresh record") { inbox.last("b")?["volume"] as? Int == 20 }
        #expect(audio.registered(.serviceRestarted) == 2)
    }

    @Test func failedRegistrationWaitsForReload() async throws {
        let audio = FakeAudio(), inbox = Inbox()
        let feed = feed(audio, inbox)
        defer { feed.stop() }
        audio.refuse([.defaultDevice(.input)])
        feed.reconcile([try entry("a")])
        try await wait("failure") { inbox.failed("a") }
        try await wait("partial listeners removed") { audio.active.isEmpty }
        audio.refuse([])
        feed.reconcile([try entry("a")])
        #expect(audio.registered(.serviceRestarted) == 1)
        feed.clearFailure()
        feed.reconcile([try entry("a")])
        try await wait("recovery") { inbox.last("a")?["output"] as? String == "Speakers" }
    }

    @Test func releasedFeedLeavesNothingBehind() async throws {
        var audio: FakeAudio? = FakeAudio()
        let isReleased = { [weak audio] in audio == nil }
        let inbox = Inbox()
        var owner: WidgetAudioFeed? = feed(try #require(audio), inbox)
        owner?.reconcile([try entry("a")])
        try await wait("initial record") { inbox.count("a") == 1 }
        owner = nil
        try await wait("listeners removed") { audio?.active.isEmpty == true }
        audio = nil
        try await wait("backend released") { isReleased() }
    }
}
