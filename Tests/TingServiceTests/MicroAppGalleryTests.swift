import AppKit
import SwiftUI
import XCTest
import TingCore
import TingWidga
@testable import Ting

@MainActor
final class MicroAppGalleryTests: XCTestCase {
    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/micro-apps/gallery", isDirectory: true)

    func index() throws -> MicroAppGallery {
        try MicroAppGallery.decode(Data(contentsOf: Self.folder.appendingPathComponent("catalog.json")))
    }

    func publishedYAML(_ listing: MicroAppGallery.Listing) throws -> String {
        try String(contentsOf: Self.folder.appendingPathComponent(listing.fileName), encoding: .utf8)
    }

    /// A made-up listing and its file, for rules that no published listing shows yet.
    func syntheticListing(catalogAuthor: String?, yamlAuthor: String?,
                          minimumTingVersion: String = "9.0.0") throws -> (MicroAppGallery.Listing, String) {
        let yaml = "format: ting.microapp/2\n" + (yamlAuthor.map { "author: \"\($0)\"\n" } ?? "")
            + "description: d\ninput: none\ncommand: echo hi\n"
        var row = ["id": "synthetic", "title": "Synthetic", "description": "Example", "dataAccess": "None", "requirements": "None",
                   "minimumTingVersion": minimumTingVersion, "sha256": MicroAppApprovals.hash(Data(yaml.utf8))]
        row["author"] = catalogAuthor
        let gallery = try MicroAppGallery.decode(JSONSerialization.data(withJSONObject: ["version": 1, "listings": [row]]))
        return (try XCTUnwrap(gallery.listings.first), yaml)
    }

    private func fixture(_ id: String = "count-text") throws -> (MicroAppGallery.Listing, Data) {
        let listing = try XCTUnwrap(index().listings.first { $0.id == id })
        return (listing, try Data(contentsOf: Self.folder.appendingPathComponent(listing.fileName)))
    }

    private func store() throws -> (MicroAppStore, [String: String]) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ting-gallery-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let config = folder.appendingPathComponent("config.json")
        let environment = ["TING_CONFIG": config.path]
        return (MicroAppStore(configURL: config, environment: environment), environment)
    }

    func testRenderGalleryPreviewOffscreen() async throws {
        guard let output = ProcessInfo.processInfo.environment["TING_GALLERY_IMAGE"] else { return }
        XCTAssertTrue(MicroAppGallerySource.isPreview, "Set TING_GALLERY_PREVIEW to the local catalog folder")
        guard MicroAppGallerySource.isPreview else { return }
        _ = NSApplication.shared
        let (_, environment) = try store()
        let config = URL(fileURLWithPath: try XCTUnwrap(environment["TING_CONFIG"]))
        let model = AppModel(presentsWindows: false, store: ConfigStore(url: config))
        let hosting = NSHostingView(rootView: MicroAppGalleryView(tingVersion: TingVersion.marketing)
            .environment(model).environment(\.colorScheme, .light)
            .background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 500),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        let size = hosting.fittingSize
        XCTAssertGreaterThan(size.height, 350, "The loaded scroll view should be visible")
        XCTAssertFalse(window.isVisible)
        window.setContentSize(size)
        hosting.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: output))
    }

    func testPublishedCatalogMatchesEveryStandaloneYAML() throws {
        let listings = try index().listings
        let yaml = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path)
            .filter { $0.hasSuffix(".yaml") }
        XCTAssertFalse(listings.isEmpty)
        XCTAssertEqual(Set(yaml), Set(listings.map(\.fileName)))
        for listing in listings {
            let data = try Data(contentsOf: Self.folder.appendingPathComponent(listing.fileName))
            XCTAssertNoThrow(try listing.validate(data), listing.fileName)
        }
    }

    /// The listings whose catalog `author` is not exactly the one of their YAML.
    private func authorMismatches(_ listings: [MicroAppGallery.Listing],
                                  yaml: (MicroAppGallery.Listing) throws -> String) throws -> [String] {
        try listings.compactMap { listing in
            let author = try MicroAppChecker.check(yaml(listing), fileName: listing.fileName).get().author
            guard listing.author != author else { return nil }
            return "\(listing.id): catalog \(listing.author ?? "none"), YAML \(author ?? "none")"
        }
    }

    func testPublishedAuthorsMatchTheFiles() throws {
        XCTAssertEqual(try authorMismatches(index().listings, yaml: publishedYAML), [])
    }

    func testAuthorMismatchesAreFound() throws {
        func mismatches(catalog: String?, yaml: String?) throws -> [String] {
            let (listing, text) = try syntheticListing(catalogAuthor: catalog, yamlAuthor: yaml)
            return try authorMismatches([listing]) { _ in text }
        }
        XCTAssertEqual(try mismatches(catalog: "@Disconnecter", yaml: "@Disconnecter"), [])
        XCTAssertEqual(try mismatches(catalog: nil, yaml: nil), [])
        XCTAssertEqual(try mismatches(catalog: "@Disconnecter", yaml: "Jane"), ["synthetic: catalog @Disconnecter, YAML Jane"])
        XCTAssertEqual(try mismatches(catalog: "@disconnecter", yaml: "@Disconnecter").count, 1, "the case counts")
        XCTAssertEqual(try mismatches(catalog: "@Disconnecter", yaml: nil), ["synthetic: catalog @Disconnecter, YAML none"])
        XCTAssertEqual(try mismatches(catalog: nil, yaml: "@Disconnecter"), ["synthetic: catalog none, YAML @Disconnecter"])
    }

    func testSearchMatchesWordsAcrossListingFields() throws {
        let gallery = try index()
        XCTAssertEqual(gallery.matching(" \n ").map(\.id), gallery.listings.map(\.id))
        XCTAssertEqual(gallery.matching("  jSOn ").map(\.id), ["format-json"])
        XCTAssertEqual(gallery.matching("markdown Automation").map(\.id), ["copy-page-link"])
        XCTAssertEqual(gallery.matching("bundle Accessibility").map(\.id), ["app-info"])
        XCTAssertEqual(gallery.matching("change-case").map(\.id), ["change-case"])
        XCTAssertEqual(gallery.matching("microphone").map(\.id), ["toggle-microphone", "microphone-status"])
        XCTAssertTrue(gallery.matching("json zzz-not-a-listing").isEmpty)
    }

    func testRefusesInvalidIndexAndComparesVersionsNumerically() throws {
        let listing = try fixture().0
        XCTAssertTrue(listing.supports(tingVersion: listing.minimumTingVersion))
        XCTAssertTrue(listing.supports(tingVersion: "0.10.0"))
        XCTAssertFalse(listing.supports(tingVersion: "0.7.9"))
        XCTAssertFalse(listing.supports(tingVersion: "dev"))

        let row: [String: String] = [
            "id": "safe-id", "title": "Tool", "description": "Example", "dataAccess": "None",
            "requirements": "None", "minimumTingVersion": "0.10.0", "sha256": String(repeating: "a", count: 64),
        ]
        let traversal = row.merging(["id": "../package"]) { _, value in value }
        let badHash = row.merging(["sha256": "not-a-hash"]) { _, value in value }
        for invalid in [[traversal], [row, row], [badHash]] {
            let data = try JSONSerialization.data(withJSONObject: ["version": 1, "listings": invalid])
            XCTAssertThrowsError(try MicroAppGallery.decode(data)) {
                XCTAssertEqual($0 as? MicroAppGallery.Problem, .invalidCatalog)
            }
        }
    }

    func testGalleryURLsPinToTheRunningReleaseTag() throws {
        let rawURL = try XCTUnwrap(MicroAppGallerySource.rawURL(tingVersion: "0.7.29"))
        XCTAssertEqual(rawURL.appendingPathComponent("catalog.json").absoluteString,
                       "https://raw.githubusercontent.com/bobuk-io/ting/v0.7.29/docs/micro-apps/gallery/catalog.json")
        XCTAssertEqual(rawURL.appendingPathComponent(try fixture().0.fileName).absoluteString,
                       "https://raw.githubusercontent.com/bobuk-io/ting/v0.7.29/docs/micro-apps/gallery/count-text.yaml")
        XCTAssertEqual(MicroAppGallerySource.webURL(tingVersion: "0.7.29")?.absoluteString,
                       "https://github.com/bobuk-io/ting/tree/v0.7.29/docs/micro-apps/gallery/")
        for invalid in ["main", "", "0.7.29/../../main"] {
            XCTAssertNil(MicroAppGallerySource.rawURL(tingVersion: invalid))
        }
    }

    func testReviewKeepsExactBytesWithoutInstallingOrGrantingApproval() throws {
        let (listing, data) = try fixture()
        let (store, environment) = try store()
        let review = try MicroAppGallerySource.Review(listing: listing, data: data, maxTimeLimit: store.maxTimeLimit)
        XCTAssertEqual(review.yaml, try XCTUnwrap(String(data: data, encoding: .utf8)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folderURL.path))
        try store.installFromGallery(review.data, listing: review.listing)
        let destination = store.folderURL.appendingPathComponent(listing.fileName)
        XCTAssertEqual(try Data(contentsOf: destination), data)
        let catalog = store.load()
        XCTAssertEqual(catalog.apps.map(\.id), [listing.id])
        XCTAssertEqual(catalog.entries.first?.contentHash, listing.sha256)
        let approvals = MicroAppApprovalStore(url: MicroAppApprovalStore.defaultURL(environment: environment))
        approvals.load()
        guard case .approve = MicroAppStartStep.first(id: listing.id, catalog: catalog,
                                                     approvals: approvals.approvals, folder: store.displayPath) else {
            return XCTFail("A new gallery app must require approval on first run")
        }
    }

    func testInstallRejectsModifiedDownloadAndLocalIDCollision() throws {
        let (listing, data) = try fixture()
        let (store, _) = try store()
        var extra = data
        extra.append(0x0A)
        XCTAssertThrowsError(try MicroAppGallerySource.Review(listing: listing, data: extra,
                                                              maxTimeLimit: store.maxTimeLimit)) {
            XCTAssertEqual($0 as? MicroAppGallery.Problem, .hashMismatch)
        }
        XCTAssertThrowsError(try store.installFromGallery(extra, listing: listing)) {
            XCTAssertEqual($0 as? MicroAppGallery.Problem, .hashMismatch)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folderURL.path))
        try FileManager.default.createDirectory(at: store.folderURL, withIntermediateDirectories: true)
        let existing = store.folderURL.appendingPathComponent("custom.yaml")
        let custom = Data("id: \(listing.id)\n".utf8) + data
        try custom.write(to: existing)
        XCTAssertThrowsError(try store.installFromGallery(data, listing: listing)) {
            XCTAssertEqual($0 as? MicroAppGallery.Problem, .alreadyExists)
        }
        XCTAssertEqual(try Data(contentsOf: existing), custom)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.folderURL.path), ["custom.yaml"])
    }

    func testInstallNeverReplacesDanglingSymlink() throws {
        let (listing, data) = try fixture()
        let (store, _) = try store()
        try FileManager.default.createDirectory(at: store.folderURL, withIntermediateDirectories: true)
        let destination = store.folderURL.appendingPathComponent(listing.fileName)
        try FileManager.default.createSymbolicLink(atPath: destination.path, withDestinationPath: "missing.yaml")
        XCTAssertThrowsError(try store.installFromGallery(data, listing: listing)) {
            XCTAssertEqual($0 as? MicroAppGallery.Problem, .alreadyExists)
        }
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: destination.path), "missing.yaml")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.folderURL.path), [listing.fileName])
    }

    // MARK: Microphone tools

    private struct MicrophoneToolError: Error { let message: String }

    private struct Microphone {
        /// The default input at each read, comma-separated; the last one repeats. `0` is no device, `x` an error.
        var inputs = "7"
        /// `x`: the switch cannot be read.
        var mute = "0"
        /// `x`: the device has no main mute switch.
        var writable = "1"
        var rejectsWrites = false
        /// Reads of the switch after a write that still return the old value.
        var staleReads = 0
    }

    private struct MicrophoneRun {
        let status: ChildProcessOutcome.End
        let output: String, error: String
        let calls: [String]
        var writes: [String] { calls.filter { $0.hasPrefix("set") } }
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ting-microphone-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    /// The one Swift step of a published listing, exactly as Ting compiles it.
    private func publishedSwift(_ id: String) throws -> String {
        let (listing, data) = try fixture(id)
        let app = try MicroAppChecker.check(String(decoding: data, as: UTF8.self), fileName: listing.fileName).get()
        XCTAssertEqual(app.steps.count, 1)
        guard case .swift(let code) = app.steps.first?.action else { throw MicrophoneToolError(message: "\(id) has no Swift step") }
        return code
    }

    private func child(_ executable: String, _ arguments: [String], environment: [String: String] = [:],
                       in folder: URL, timeLimit: TimeInterval) async -> ChildProcessOutcome {
        await ChildProcess.run(.init(executable: executable, arguments: arguments,
                                     environment: environment.merging(["PATH": "/usr/bin:/bin", "HOME": folder.path,
                                                                       "TMPDIR": folder.path]) { own, _ in own },
                                     workingDirectory: folder.path, timeLimit: timeLimit))
    }

    /// Compile the published source with the flags of `SwiftProgram`. With `fake`, the functions of that file
    /// take the place of the Core Audio ones, because a module's own declarations hide imported ones.
    private func compile(_ id: String, fake: String?) async throws -> URL {
        let folder = try temporaryFolder()
        try publishedSwift(id).write(to: folder.appendingPathComponent("main.swift"), atomically: true, encoding: .utf8)
        try fake?.write(to: folder.appendingPathComponent("FakeCoreAudio.swift"), atomically: true, encoding: .utf8)
        let binary = folder.appendingPathComponent("tool")
        let result = await child("/usr/bin/swiftc", ["-O", "-warnings-as-errors", "-module-name", "TingMicro", "main.swift"]
            + (fake == nil ? [] : ["FakeCoreAudio.swift"]) + ["-o", binary.path], in: folder, timeLimit: 120)
        guard result.end == .exited(0) else { throw MicrophoneToolError(message: "\(id): \(result.end) \(result.stderrText)") }
        return binary
    }

    /// The published program over the fake. Refuses a binary that could still reach the real Core Audio.
    private func fakeTool(_ id: String) async throws -> (Microphone) async throws -> MicrophoneRun {
        let binary = try await compile(id, fake: Self.fakeCoreAudio)
        let folder = binary.deletingLastPathComponent()
        let symbols = await child("/usr/bin/nm", ["-u", binary.path], in: folder, timeLimit: 30)
        guard symbols.end == .exited(0), !symbols.stdoutText.contains("_AudioObject") else {
            throw MicrophoneToolError(message: "\(id) is not run, it links the real Core Audio: \(symbols.stdoutText)\(symbols.stderrText)")
        }
        return { microphone in
            let log = folder.appendingPathComponent(UUID().uuidString)
            try Data().write(to: log)
            let result = await self.child(binary.path, [], environment: [
                "FAKE_LOG": log.path, "FAKE_INPUTS": microphone.inputs, "FAKE_MUTE": microphone.mute,
                "FAKE_WRITABLE": microphone.writable, "FAKE_REJECTS": microphone.rejectsWrites ? "1" : "0",
                "FAKE_STALE_READS": String(microphone.staleReads),
            ], in: folder, timeLimit: 10)
            return MicrophoneRun(status: result.end, output: result.stdoutText, error: result.stderrText,
                                 calls: try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init))
        }
    }

    /// Core Audio without hardware, in the module of the tool. It answers only for the main mute switch of the
    /// input side of the current default input, and logs the reads and writes of that switch.
    private static let fakeCoreAudio = """
        import CoreAudio
        import Foundation

        /// A namespace, so that no name clashes with one of the tool.
        private enum Fake {
            static func setting(_ name: String) -> String { ProcessInfo.processInfo.environment["FAKE_" + name] ?? "" }
            static var inputs = setting("INPUTS").split(separator: ",").map { UInt32($0) }
            static var mute = UInt32(setting("MUTE"))
            static var written: UInt32?
            static var staleReads = Int(setting("STALE_READS")) ?? 0
            static let log = fopen(setting("LOG"), "a")!
            static let failure = OSStatus(kAudioHardwareUnspecifiedError)

            static func record(_ line: String) { fputs(line + "\\n", log); fflush(log) }

            static func isMute(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
                object != 0 && object != AudioObjectID(kAudioObjectSystemObject)
                    && address.mSelector == kAudioDevicePropertyMute && address.mScope == kAudioDevicePropertyScopeInput
                    && address.mElement == kAudioObjectPropertyElementMain
            }
        }

        func AudioObjectGetPropertyData(_ object: AudioObjectID, _ address: UnsafePointer<AudioObjectPropertyAddress>,
                                        _ qualifierSize: UInt32, _ qualifier: UnsafeRawPointer?,
                                        _ size: UnsafeMutablePointer<UInt32>, _ data: UnsafeMutableRawPointer) -> OSStatus {
            let value: UInt32?
            if Fake.isMute(object, address.pointee) {
                Fake.record("get \\(object)")
                if let new = Fake.written {
                    if Fake.staleReads == 0 { Fake.mute = new } else { Fake.staleReads -= 1 }
                }
                value = Fake.mute
            } else if object == AudioObjectID(kAudioObjectSystemObject),
                      address.pointee.mSelector == kAudioHardwarePropertyDefaultInputDevice {
                value = Fake.inputs.count > 1 ? Fake.inputs.removeFirst() : Fake.inputs[0]
            } else { value = nil }
            guard let value else { return Fake.failure }
            data.storeBytes(of: value, as: UInt32.self)
            size.pointee = 4
            return noErr
        }

        func AudioObjectIsPropertySettable(_ object: AudioObjectID, _ address: UnsafePointer<AudioObjectPropertyAddress>,
                                           _ settable: UnsafeMutablePointer<DarwinBoolean>) -> OSStatus {
            guard Fake.isMute(object, address.pointee), let writable = UInt32(Fake.setting("WRITABLE")) else { return Fake.failure }
            settable.pointee = DarwinBoolean(writable == 1)
            return noErr
        }

        func AudioObjectSetPropertyData(_ object: AudioObjectID, _ address: UnsafePointer<AudioObjectPropertyAddress>,
                                        _ qualifierSize: UInt32, _ qualifier: UnsafeRawPointer?,
                                        _ size: UInt32, _ data: UnsafeRawPointer) -> OSStatus {
            let value = data.load(as: UInt32.self)
            Fake.record("set \\(object) \\(value)" + (Fake.isMute(object, address.pointee) ? "" : " of another property"))
            if Fake.setting("REJECTS") == "1" { return Fake.failure }
            Fake.written = value
            return noErr
        }
        """

    func testToggleMicrophoneWritesOnceAndVerifies() async throws {
        let toggle = try await fakeTool("toggle-microphone")
        let cases: [(name: String, microphone: Microphone, writes: [String], error: String?)] = [
            ("mutes", .init(mute: "0"), ["set 7 1"], nil),
            ("unmutes", .init(mute: "1"), ["set 7 0"], nil),
            ("applied late", .init(staleReads: 5), ["set 7 1"], nil),
            ("never applied", .init(staleReads: .max), ["set 7 1"], "not verified"),
            ("rejected", .init(rejectsWrites: true), ["set 7 1"], "rejected"),
            ("input changed before the write", .init(inputs: "7,8"), [], "Try again"),
            ("input changed after the write", .init(inputs: "7,7,8"), ["set 7 1"], "Check both inputs"),
            ("input changed while waiting", .init(inputs: "7,7,7,8", staleReads: 5), ["set 7 1"], "Check both inputs"),
            ("no input", .init(inputs: "0"), [], "No default microphone"),
            ("input unreadable", .init(inputs: "x"), [], "No default microphone"),
            ("mute read-only", .init(writable: "0"), [], "no usable main mute"),
            ("no main mute", .init(writable: "x"), [], "no usable main mute"),
            ("mute unreadable", .init(mute: "x"), [], "no usable main mute"),
        ]
        for (name, microphone, writes, error) in cases {
            let run = try await toggle(microphone)
            XCTAssertEqual(run.writes, writes, name)
            XCTAssertEqual(run.status, .exited(error == nil ? 0 : 1), name)
            XCTAssertTrue(error.map(run.error.contains) ?? run.error.isEmpty, "\(name): \(run.error)")
            XCTAssertLessThanOrEqual(run.calls.count, 13, "\(name): one read, one write and at most 11 checks")
        }
    }

    func testMicrophoneStatusOnlyReads() async throws {
        let status = try await fakeTool("microphone-status")
        let cases: [(name: String, microphone: Microphone, output: String)] = [
            ("unmuted", .init(mute: "0"), "🟢 Unmuted"),
            ("muted", .init(mute: "1"), "🔴 Muted"),
            ("no input", .init(inputs: "0"), "? No input"),
            ("input unreadable", .init(inputs: "x"), "? No input"),
            ("mute read-only", .init(writable: "0"), "? Unavailable"),
            ("no main mute", .init(writable: "x"), "? Unavailable"),
            ("mute unreadable", .init(mute: "x"), "? Unavailable"),
            ("input changed", .init(inputs: "7,8"), "? Unavailable"),
        ]
        for (name, microphone, output) in cases {
            let run = try await status(microphone)
            XCTAssertEqual(run.writes, [], name)
            XCTAssertEqual(run.output, output + "\n", name)
            XCTAssertEqual(run.status, .exited(0), name)
        }
    }

    /// Only compiled: these two programs would use the real microphone.
    func testMicrophoneToolsCompileAgainstCoreAudioWithoutWarnings() async throws {
        for id in ["toggle-microphone", "microphone-status"] {
            _ = try await compile(id, fake: nil)
        }
    }

    func testMicrophoneToolsInstallAloneAndTheIndicatorRunsOnlyTheStatus() throws {
        for id in ["toggle-microphone", "microphone-status"] {
            let (listing, data) = try fixture(id)
            XCTAssertEqual(listing.author, "@Disconnecter")
            XCTAssertFalse(listing.supports(tingVersion: "0.10.9"), id)
            let (apps, environment) = try store()
            try apps.installFromGallery(data, listing: listing)
            let installed = apps.load().apps
            XCTAssertEqual(installed.map(\.id), [id])
            guard id == "microphone-status", let status = installed.first else { continue }

            // The README's two files beside the status tool alone, in the widget folder of the same temporary config.
            let readme = try String(contentsOf: Self.folder.appendingPathComponent("README.md"), encoding: .utf8)
            let section = try XCTUnwrap(readme.components(separatedBy: "\n### Microphone menu bar indicator\n").last?
                .components(separatedBy: "\n## ").first)
            let blocks = section.components(separatedBy: "```yaml\n").dropFirst().compactMap { $0.components(separatedBy: "```").first }
            XCTAssertEqual(blocks.count, 2)
            let config = URL(fileURLWithPath: try XCTUnwrap(environment["TING_CONFIG"]))
            let widgets = WidgaStore.folderURL(configURL: config, environment: environment)
            try FileManager.default.createDirectory(at: widgets, withIntermediateDirectories: true)
            for (name, yaml) in zip(["mic-state.yaml", "layout.yaml"], blocks) {
                try yaml.write(to: widgets.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let catalog = WidgetCatalog.load(folder: widgets, microIDs: [id])
            XCTAssertEqual(catalog.issues, [])
            XCTAssertEqual(catalog.entries.map(\.isPlaced), [true])
            XCTAssertEqual(catalog.layout?.panelWarnings, [])
            XCTAssertEqual(catalog.microSources(ofWidget: "microphone", disabled: []), [id])
            XCTAssertNoThrow(try catalog.validDefinitions.first?.source.validate(status))
        }
    }
}
