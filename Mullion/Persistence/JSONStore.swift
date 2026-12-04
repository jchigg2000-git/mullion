import Foundation
import os

/// Atomic, debounced Codable storage. Loads on init, writes 500ms after the
/// last mutation. `reload()` is the menu-driven refresh path. Synchronous;
/// all calls must happen on the main thread.
///
/// A config file that exists but cannot be decoded (a hand-edit with a stray
/// comma, a file written by a newer build) is never silently replaced: the
/// store keeps running on its in-memory value, logs the failure, and copies
/// the unreadable bytes aside (`<name>.unreadable-<timestamp>`) before the
/// next write would overwrite them.
///
/// A `reload()` that arrives while an edit is still waiting out its debounce
/// keeps the edit: the config watcher reloads every store whenever any one of
/// them writes, so re-reading here would drop the edit from memory and the
/// pending write would then save the older file back. If the file changed on
/// disk in that window (a hand-edit racing an in-app edit), the in-app edit
/// still wins and the file's bytes are copied aside as
/// `<name>.conflict-<timestamp>`.
@MainActor
final class JSONStore<Model: Codable> {
    private let url: URL
    private(set) var value: Model
    private let debounce: TimeInterval
    private var debouncer: DispatchWorkItem?
    /// A mutation has been made that no write has covered yet.
    private var hasPendingWrite = false
    /// The file at `url` was last seen, and could not be decoded.
    private var diskFileUnreadable = false
    /// The bytes last read from or written to `url` (`nil`: none yet, or the
    /// file was missing). Tells our own last state of the file apart from an
    /// edit made underneath a pending write.
    private var lastSyncedData: Data?

    private static var log: Logger { Logger(subsystem: "com.mullion.Mullion", category: "json-store") }

    init(url: URL, default fallback: Model, debounce: TimeInterval = 0.5) {
        self.url = url
        self.debounce = debounce
        let data = try? Data(contentsOf: url)
        self.lastSyncedData = data
        do {
            self.value = try Self.decode(data, from: url)
        } catch {
            self.value = fallback
            noteReadFailure(error, keeping: "defaults")
        }
    }

    func update(_ transform: (inout Model) -> Void) {
        transform(&value)
        scheduleWrite()
    }

    func replace(_ newValue: Model) {
        value = newValue
        scheduleWrite()
    }

    func reload() {
        let data = try? Data(contentsOf: url)
        if hasPendingWrite {
            keepPendingEdit(over: data)
            return
        }
        lastSyncedData = data
        do {
            value = try Self.decode(data, from: url)
            diskFileUnreadable = false
        } catch {
            noteReadFailure(error, keeping: "the in-memory value")
        }
    }

    /// `reload()` with an edit still inside its debounce. The edit is the
    /// newest state and the pending write will put it on disk; whatever is on
    /// disk now is either our own last write (nothing to do) or someone
    /// else's edit, which is saved aside before that write replaces it.
    private func keepPendingEdit(over data: Data?) {
        guard let data, !data.isEmpty, data != lastSyncedData else {
            Self.log.debug("\(self.url.lastPathComponent, privacy: .public): reload skipped, an unsaved edit is pending")
            return
        }
        Self.log.notice("\(self.url.lastPathComponent, privacy: .public) changed on disk while an in-app edit was pending; keeping the in-app edit and saving a copy of the file")
        saveCopy(of: data, suffix: "conflict")
        lastSyncedData = data
        // Those bytes are now kept; an earlier unreadable version is already
        // gone from disk, so there is nothing left for the write to preserve.
        diskFileUnreadable = false
    }

    func flush() {
        debouncer?.cancel()
        debouncer = nil
        hasPendingWrite = false
        writeNow()
    }

    /// Write only if a mutation is waiting out its debounce. For app quit:
    /// an edit made in the last half second would otherwise be lost, while an
    /// unconditional flush would overwrite a hand-edit the file watcher has
    /// not reloaded yet.
    func flushIfPending() {
        guard hasPendingWrite else { return }
        flush()
    }

    private func scheduleWrite() {
        debouncer?.cancel()
        hasPendingWrite = true
        let item = DispatchWorkItem { [self] in
            debouncer = nil
            hasPendingWrite = false
            writeNow()
        }
        debouncer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + debounce, execute: item)
    }

    private func writeNow() {
        if diskFileUnreadable {
            preserveUnreadableFile()
        }
        do {
            lastSyncedData = try Self.write(value, to: url)
            diskFileUnreadable = false
        } catch {
            Self.log.error("could not write \(self.url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// A missing file is the normal first-run state; anything else that
    /// stops a read is worth a log line and a flag so the bytes get saved.
    private func noteReadFailure(_ error: Error, keeping kept: String) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        diskFileUnreadable = true
        Self.log.error("\(self.url.lastPathComponent, privacy: .public) exists but could not be read (\(error.localizedDescription, privacy: .public)); keeping \(kept, privacy: .public) and saving a copy of the file before it is overwritten")
    }

    private func preserveUnreadableFile() {
        defer { diskFileUnreadable = false }
        // An empty file holds nothing worth keeping.
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return }
        saveCopy(of: data, suffix: "unreadable")
    }

    /// Writes `data` beside the store's file as `<name>.<suffix>-<timestamp>`
    /// (plus a short random tag if that name is taken). Never overwrites.
    private func saveCopy(of data: Data, suffix: String) {
        let fm = FileManager.default
        let stamp = Self.backupStamp.string(from: Date())
        var backup = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).\(suffix)-\(stamp)")
        if fm.fileExists(atPath: backup.path) {
            backup.deleteLastPathComponent()
            backup.appendPathComponent("\(url.lastPathComponent).\(suffix)-\(stamp)-\(UUID().uuidString.prefix(4))")
        }
        do {
            try data.write(to: backup, options: .withoutOverwriting)
            Self.log.notice("saved \(suffix, privacy: .public) \(self.url.lastPathComponent, privacy: .public) as \(backup.lastPathComponent, privacy: .public)")
        } catch {
            Self.log.error("could not save a copy of \(suffix, privacy: .public) \(self.url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private static var backupStamp: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }

    /// `data` is the file's contents, `nil` when it could not be read (most
    /// often: missing). Re-reads in that case only to throw the real error.
    private static func decode(_ data: Data?, from url: URL) throws -> Model {
        let bytes = try data ?? Data(contentsOf: url)
        return try JSONDecoder().decode(Model.self, from: bytes)
    }

    /// Returns the bytes written.
    private static func write(_ value: Model, to url: URL) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
        return data
    }
}
