import AudioToolbox
import CoreAudio
import Foundation
import os
import TingWidga

// ==============================================================================
// Record
// ==============================================================================

/// One complete record of `system: audio`. A missing device or control is nil, not a failure.
struct WidgetAudioState: Equatable, Encodable {
    var output: String?
    var input: String?
    var volume: Int?
    var muted: Bool?

    private enum CodingKeys: String, CodingKey { case output, input, volume, muted, hasVolume }

    // A key missing from the record is a binding error in a view, so nil is written as null.
    // The synthesized version would leave it out. Rules cannot match null, hence `hasVolume`.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(output, forKey: .output)
        try c.encode(input, forKey: .input)
        try c.encode(volume, forKey: .volume)
        try c.encode(muted, forKey: .muted)
        try c.encode(volume != nil, forKey: .hasVolume)
    }

    static func percent(_ scalar: Float) -> Int? {
        guard scalar.isFinite else { return nil }
        return Int((min(max(scalar, 0), 1) * 100).rounded())
    }
}

// ==============================================================================
// Core Audio
// ==============================================================================

enum WidgetAudioDirection: Hashable, Sendable { case output, input }

enum WidgetAudioProperty: Hashable, Sendable {
    case serviceRestarted, defaultDevice(WidgetAudioDirection)
    case name(AudioObjectID), volume(AudioObjectID), mute(AudioObjectID)
}

/// The part of Core Audio that the monitor reads. Tests replace it.
protocol WidgetAudioBackend: AnyObject, Sendable {
    func defaultDevice(_ direction: WidgetAudioDirection) -> AudioObjectID?
    func name(of device: AudioObjectID) -> String?
    func volume(of device: AudioObjectID) -> Float?
    func isMuted(_ device: AudioObjectID) -> Bool?
    /// Calls `handler` on any thread after a change. The result removes the listener.
    func observe(_ property: WidgetAudioProperty, handler: @escaping @Sendable () -> Void) throws -> @Sendable () -> Void
}

final class WidgetCoreAudio: WidgetAudioBackend {
    // Swift can wrap a closure in a new block on every call, and Core Audio removes a block listener
    // by its identity. The C listener is identified exactly by its function and client data. The client
    // data is a number, not a pointer, so a callback that races with removal finds no entry and is ignored.
    private struct Listeners {
        var last: UInt = 0
        var handlers: [UInt: @Sendable () -> Void] = [:]
    }
    private static let listeners = OSAllocatedUnfairLock(initialState: Listeners())
    private static let listener: AudioObjectPropertyListenerProc = { _, _, _, data in
        let id = UInt(bitPattern: data)
        let handler = WidgetCoreAudio.listeners.withLock { $0.handlers[id] }
        handler?()
        return noErr
    }

    private static func target(_ property: WidgetAudioProperty) -> (AudioObjectID, AudioObjectPropertyAddress) {
        func address(_ selector: AudioObjectPropertySelector,
                     _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
            .init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        switch property {
        case .serviceRestarted: return (system, address(kAudioHardwarePropertyServiceRestarted))
        case .defaultDevice(.output): return (system, address(kAudioHardwarePropertyDefaultOutputDevice))
        case .defaultDevice(.input): return (system, address(kAudioHardwarePropertyDefaultInputDevice))
        case .name(let device): return (device, address(kAudioObjectPropertyName))
        // Many devices have a volume per channel only. The virtual main volume covers them too.
        case .volume(let device):
            return (device, address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput))
        case .mute(let device): return (device, address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput))
        }
    }

    private func read<Value>(_ property: WidgetAudioProperty, into value: inout Value) -> Bool {
        var (object, address) = Self.target(property)
        guard AudioObjectHasProperty(object, &address) else { return false }
        var size = UInt32(MemoryLayout<Value>.size)
        return withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        } == noErr
    }

    func defaultDevice(_ direction: WidgetAudioDirection) -> AudioObjectID? {
        var device = AudioObjectID(kAudioObjectUnknown)
        guard read(.defaultDevice(direction), into: &device), device != kAudioObjectUnknown else { return nil }
        return device
    }

    func name(of device: AudioObjectID) -> String? {
        var name: Unmanaged<CFString>?
        guard read(.name(device), into: &name) else { return nil }
        return name?.takeRetainedValue() as String?
    }

    func volume(of device: AudioObjectID) -> Float? {
        var volume: Float32 = 0
        return read(.volume(device), into: &volume) ? volume : nil
    }

    func isMuted(_ device: AudioObjectID) -> Bool? {
        var muted: UInt32 = 0
        return read(.mute(device), into: &muted) ? muted != 0 : nil
    }

    func observe(_ property: WidgetAudioProperty, handler: @escaping @Sendable () -> Void) throws -> @Sendable () -> Void {
        let id = Self.listeners.withLock { state in
            state.last += 1
            state.handlers[state.last] = handler
            return state.last
        }
        let (object, address) = Self.target(property)
        var added = address
        let status = AudioObjectAddPropertyListener(object, &added, Self.listener, UnsafeMutableRawPointer(bitPattern: id))
        guard status == noErr else {
            Self.listeners.withLock { _ = $0.handlers.removeValue(forKey: id) }
            // Only the status: a device name can contain the name of a person.
            throw WidgetError("Core Audio listener failed with status \(status)")
        }
        return {
            Self.listeners.withLock { _ = $0.handlers.removeValue(forKey: id) }
            // Fails harmlessly when the device is gone or the audio service restarted.
            var removed = address
            AudioObjectRemovePropertyListener(object, &removed, Self.listener, UnsafeMutableRawPointer(bitPattern: id))
        }
    }
}

// ==============================================================================
// Monitor
// ==============================================================================

/// Turns Core Audio notifications into complete records. All state lives on `queue`, because
/// Core Audio calls can block and its callbacks arrive on other threads.
final class WidgetAudioMonitor: @unchecked Sendable {
    typealias Event = Result<Data, Error>
    private typealias Remove = @Sendable () -> Void

    private let queue = DispatchQueue(label: "io.bobuk.ting.widga.audio", qos: .utility)
    private let backend: WidgetAudioBackend
    private var output: AsyncStream<Event>.Continuation?
    private var systemListeners: [Remove] = []
    private var deviceListeners: [WidgetAudioDirection: [Remove]] = [:]
    private var devices: [WidgetAudioDirection: AudioObjectID] = [:]
    private var hasVolumeListener = false
    private var hasMuteListener = false
    private var last: WidgetAudioState?

    private init(_ backend: WidgetAudioBackend, output: AsyncStream<Event>.Continuation) {
        self.backend = backend
        self.output = output
    }

    /// Listens until the stream is cancelled or released. Each record is complete, so a slow
    /// reader needs only the newest. The stream ends by itself only after a failure.
    static func events(from backend: WidgetAudioBackend) -> AsyncStream<Event> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let monitor = WidgetAudioMonitor(backend, output: continuation)
            // The stream owns the monitor through this handler; `stop` drops the way back.
            continuation.onTermination = { _ in monitor.queue.async { monitor.stop() } }
            monitor.queue.async { monitor.start() }
        }
    }

    private func observe(_ property: WidgetAudioProperty,
                         _ change: @escaping @Sendable (WidgetAudioMonitor) -> Void) throws -> Remove {
        try backend.observe(property) { [weak self] in
            guard let self else { return }
            self.queue.async {
                // A callback can still be queued when its listener is removed.
                guard self.output != nil else { return }
                change(self)
            }
        }
    }

    /// Also runs after a restart of the audio service, which forgets every listener.
    private func start() {
        guard output != nil else { return }
        removeListeners()
        // Listen before reading, so that a change in between is not lost.
        do {
            systemListeners.append(try observe(.serviceRestarted) { $0.start() })
            for direction in [WidgetAudioDirection.output, .input] {
                systemListeners.append(try observe(.defaultDevice(direction)) {
                    $0.follow(direction)
                    $0.publish()
                })
            }
        } catch {
            // Without these listeners the record would silently go stale.
            output?.yield(.failure(error))
            output?.finish()
            stop()
            return
        }
        follow(.output)
        follow(.input)
        publish()
    }

    /// Moves the device listeners to the current default device. An equal ID is not skipped:
    /// a device that was unplugged and came back can have the same ID without our listeners.
    private func follow(_ direction: WidgetAudioDirection) {
        deviceListeners.removeValue(forKey: direction)?.forEach { $0() }
        devices[direction] = backend.defaultDevice(direction)
        if direction == .output {
            hasVolumeListener = false
            hasMuteListener = false
        }
        guard let device = devices[direction] else { return }
        // A device can disappear at any moment and need not support every property. That is not a
        // failure of the source: a disappearing default device brings its own notification.
        func listen(_ property: WidgetAudioProperty) -> Bool {
            guard let remove = try? observe(property, { $0.publish() }) else { return false }
            deviceListeners[direction, default: []].append(remove)
            return true
        }
        _ = listen(.name(device))
        if direction == .output {
            hasVolumeListener = listen(.volume(device))
            hasMuteListener = listen(.mute(device))
        }
    }

    private func publish() {
        var state = WidgetAudioState()
        if let device = devices[.output] {
            state.output = backend.name(of: device)
            // A value that cannot be followed is reported as unavailable, never as a stale number.
            if hasVolumeListener { state.volume = backend.volume(of: device).flatMap(WidgetAudioState.percent) }
            if hasMuteListener { state.muted = backend.isMuted(device) }
        }
        state.input = devices[.input].flatMap(backend.name)
        guard state != last else { return }
        last = state
        let encoder = JSONEncoder()
        // Blocks compare records by their bytes.
        encoder.outputFormatting = .sortedKeys
        output?.yield(Result { try encoder.encode(state) })
    }

    private func removeListeners() {
        systemListeners.forEach { $0() }
        systemListeners = []
        deviceListeners.values.joined().forEach { $0() }
        deviceListeners = [:]
    }

    private func stop() {
        output = nil
        removeListeners()
    }
}

// ==============================================================================
// Subscribers
// ==============================================================================

/// One monitor for all enabled audio blocks. It runs from the first subscriber to the last.
@MainActor final class WidgetAudioFeed {
    typealias Event = WidgetAudioMonitor.Event
    private let backend: WidgetAudioBackend
    private let receive: (String, Event) -> Void
    private var consumers: [String: WidgetDefinition.Source] = [:]
    private var latest: Event?
    private var task: Task<Void, Never>?

    init(backend: WidgetAudioBackend = WidgetCoreAudio(), receive: @escaping (String, Event) -> Void) {
        self.backend = backend
        self.receive = receive
    }

    deinit { task?.cancel() }

    func reconcile(_ entries: [WidgetSession.Entry]) {
        let previous = consumers
        consumers = Dictionary(entries.filter(\.source.isAudio).map { ($0.id, $0.source) },
                               uniquingKeysWith: { first, _ in first })
        guard !consumers.isEmpty else { return stop() }
        if let latest {
            // An edited source gets a new block under the same ID, which has no data yet.
            // After an edit of the view alone, the block binds its own data again.
            for (id, source) in consumers where previous[id] != source { receive(id, latest) }
        } else if task == nil {
            start()
        }
    }

    private func start() {
        let events = WidgetAudioMonitor.events(from: backend)
        task = Task { [weak self] in
            for await event in events {
                guard !Task.isCancelled, let self else { return }
                self.latest = event
                for id in self.consumers.keys { self.receive(id, event) }
            }
            // Cancelled tasks were already replaced or dropped by `stop`.
            guard !Task.isCancelled else { return }
            self?.task = nil
        }
    }

    /// After a failure the monitor has ended. Forget it on explicit Reload; the next
    /// `reconcile` starts a new one.
    func clearFailure() {
        if case .failure = latest { stop() }
    }

    func stop() {
        task?.cancel()
        task = nil
        latest = nil
        consumers = [:]
    }
}
