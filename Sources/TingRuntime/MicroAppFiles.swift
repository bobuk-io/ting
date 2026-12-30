import Darwin
import Foundation
import TingCore

/// Shared discovery and hashing for Ting, the Widga resident and its offline checker.
package enum MicroAppFiles {
    package static func readFiles(in folderURL: URL, libraries: MicroAppLibraries, maxTimeLimit: Int) throws
        -> [(file: String, result: Result<MicroApp, MicroAppFailure>, hash: String)] {
        let manager = FileManager.default
        let names = try manager.contentsOfDirectory(atPath: folderURL.path)
        return names.filter(Self.isMicroAppFile).compactMap { name in
            let url = folderURL.appendingPathComponent(name)
            func failure(_ message: String, hash: String = "") -> (String, Result<MicroApp, MicroAppFailure>, String) {
                (name, .failure(MicroAppFailure(issues: [MicroAppIssue(file: name, line: 1, message: message)])), hash)
            }
            switch read(url) {
            case .missing, .notRegular: return nil
            case .failed(let message, let hash): return failure(message, hash: hash)
            case .text(let text, let hash):
                return (name, MicroAppChecker.check(text, fileName: name, libraries: libraries, maxTimeLimit: maxTimeLimit), hash)
            }
        }
    }

    /// The library files of `folderURL`, with a problem for each one that cannot be read.
    /// `MicroAppLibraries.read` leaves those out silently, which is right for a run but would make
    /// a listing look complete when it is not. Throws when the folder itself cannot be listed.
    package static func readLibraries(in folderURL: URL) throws -> (libraries: MicroAppLibraries, unreadable: [MicroAppIssue]) {
        var sources: [MicroAppLibrarySource] = []
        var unreadable: [MicroAppIssue] = []
        for name in try FileManager.default.contentsOfDirectory(atPath: folderURL.path).filter(Self.isLibraryFile).sorted() {
            let stem = String(name.dropLast(MicroAppChecker.fileExtension.count + 1))
            let file = MicroAppLibraries.file(for: stem)
            func problem(_ message: String) { unreadable.append(MicroAppIssue(file: file, line: 1, message: message)) }
            switch read(folderURL.appendingPathComponent(name)) {
            case .text(let text, _): sources.append(MicroAppLibrarySource(name: stem, file: file, text: text))
            case .failed(let message, _): problem(message)
            case .missing: problem("the file does not exist; is it a broken link?")
            case .notRegular: problem("not a regular file")
            }
        }
        return (MicroAppLibraries(sources), unreadable)
    }

    private enum ReadResult {
        case text(String, hash: String)
        /// `hash` is empty when the bytes were not read.
        case failed(String, hash: String)
        case missing
        case notRegular
    }

    /// Reads one file of at most `MicroAppChecker.maxFileSize` bytes.
    private static func read(_ url: URL) -> ReadResult {
        // Follow symlinks used by dotfile managers, but check the open
        // descriptor before reading. A pipe must never block catalog loading.
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return errno == ENOENT ? .missing : .failed(String(cString: strerror(errno)), hash: "") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return .notRegular }
        let limit = MicroAppChecker.maxFileSize
        guard info.st_size <= limit else { return .failed(MicroAppChecker.tooLargeMessage, hash: "") }
        do {
            var data = Data()
            while let chunk = try handle.read(upToCount: limit + 1 - data.count), !chunk.isEmpty {
                data.append(chunk)
                guard data.count <= limit else { return .failed(MicroAppChecker.tooLargeMessage, hash: "") }
            }
            // The hash is of exactly the bytes that were checked, so an approval covers what runs.
            let hash = MicroAppApprovals.hash(data)
            guard let text = String(data: data, encoding: .utf8) else { return .failed(MicroAppChecker.notUTF8Message, hash: hash) }
            return .text(text, hash: hash)
        } catch {
            return .failed("cannot read the file: \(error.localizedDescription)", hash: "")
        }
    }

    package static func isMicroAppFile(_ name: String) -> Bool {
        isLibraryFile(name) || (!name.hasPrefix(".") && MicroAppJavaScript.isFile(name))
    }

    /// Libraries are YAML only.
    package static func isLibraryFile(_ name: String) -> Bool {
        !name.hasPrefix(".") && name.hasSuffix("." + MicroAppChecker.fileExtension)
    }
}
