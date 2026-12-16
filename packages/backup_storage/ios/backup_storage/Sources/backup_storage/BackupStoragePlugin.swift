import CryptoKit
import Darwin
import Flutter
import Foundation
import UIKit
import UniformTypeIdentifiers

public final class BackupStoragePlugin: NSObject, FlutterPlugin, UIDocumentPickerDelegate {
    private static let maxEntries = 128
    private static let maxVaultBytes = 2 * 1024 * 1024
    private static let maxEnvelopeBytes = 4 * 1024 * 1024
    private static let maxTimeoutMs = 29_500
    private static let maxDownloadRequests = 8

    private let io = DispatchQueue(label: "com.bullbitcoin.backup_storage.folder")
    private weak var registrar: FlutterPluginRegistrar?
    private var picker: UIDocumentPickerViewController?
    private var pendingPick: Pick?
    // Accessed only on io; a lease owns a picker URL, never a durable grant.
    private var selections: [String: Selection] = [:]

    private struct Pick {
        let result: FlutterResult
        let purpose: PickPurpose
        let deadline: DispatchTime
    }

    private enum PickPurpose {
        case configuration, discovery, vault(writable: Bool)

        var requiresWrite: Bool {
            switch self {
            case .configuration: return true
            case .discovery: return false
            case let .vault(writable): return writable
            }
        }
    }

    private struct Selection {
        let url: URL
        let writable: Bool
    }

    private struct Deadline {
        let end: DispatchTime

        func check() throws {
            guard DispatchTime.now() < end else { throw FolderError.unavailable }
        }
    }

    private init(registrar: FlutterPluginRegistrar) {
        self.registrar = registrar
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "com.bullbitcoin.backup_storage/folder",
            binaryMessenger: registrar.messenger()
        )
        registrar.addMethodCallDelegate(BackupStoragePlugin(registrar: registrar), channel: channel)
        ICloudBackupStorageChannel.register(with: registrar)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "pick":
            let args = call.arguments as? [String: Any]
            let purpose: PickPurpose = args?["purpose"] as? String == "discovery"
                ? .discovery : .configuration
            pick(result, purpose: purpose)
        case "pickVaultFolder":
            guard let args = call.arguments as? [String: Any],
                  let writable = args["writable"] as? Bool else {
                result(FlutterError(code: "unexpected", message: nil, details: nil))
                return
            }
            pick(result, purpose: .vault(writable: writable))
        case "inspect", "list", "listBounded", "create", "read", "delete",
             "closeSelection", "persistSelection", "release":
            schedule(call, result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func schedule(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        let milliseconds = args?["timeoutMs"] as? Int ?? Self.maxTimeoutMs
        guard (1...Self.maxTimeoutMs).contains(milliseconds) else {
            result(FlutterError(code: "unexpected", message: nil, details: nil))
            return
        }
        let deadline = Deadline(end: .now() + .milliseconds(milliseconds))
        // The handler, watchdog, and result delivery all run on the main queue.
        var finished = false
        let finish: FlutterResult = { value in
            guard !finished else { return }
            finished = true
            result(value)
        }
        let watchdog = DispatchWorkItem {
            finish(FlutterError(code: "unavailable", message: nil, details: nil))
        }
        DispatchQueue.main.asyncAfter(deadline: deadline.end, execute: watchdog)
        io.async {
            self.respond({ value in
                watchdog.cancel()
                if DispatchTime.now() >= deadline.end {
                    finish(FlutterError(code: "unavailable", message: nil, details: nil))
                } else {
                    finish(value)
                }
            }) { try self.operate(call, deadline: deadline) }
        }
    }

    private func pick(_ result: @escaping FlutterResult, purpose: PickPurpose) {
        guard picker == nil, var presenter = registrar?.viewController else {
            result(FlutterError(code: "unavailable", message: nil, details: nil))
            return
        }
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        guard presenter.viewIfLoaded?.window != nil else {
            result(FlutterError(code: "unavailable", message: nil, details: nil))
            return
        }

        let dialog = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        dialog.delegate = self
        dialog.allowsMultipleSelection = false
        let deadline = DispatchTime.now() + 115
        picker = dialog
        pendingPick = Pick(result: result, purpose: purpose, deadline: deadline)
        presenter.present(dialog, animated: true)

        DispatchQueue.main.asyncAfter(deadline: deadline) { [weak self, weak dialog] in
            guard let self, let dialog, let pick = self.finishPick(dialog) else { return }
            dialog.dismiss(animated: true)
            pick.result(FlutterError(code: "unavailable", message: nil, details: nil))
        }
    }

    private func finishPick(_ dialog: UIDocumentPickerViewController) -> Pick? {
        guard picker === dialog else { return nil }
        let callback = pendingPick
        picker = nil
        pendingPick = nil
        return callback
    }

    public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        guard let pick = finishPick(controller) else { return }
        let code = DispatchTime.now() < pick.deadline ? "cancelled" : "unavailable"
        pick.result(FlutterError(code: code, message: nil, details: nil))
    }

    public func documentPicker(
        _ controller: UIDocumentPickerViewController,
        didPickDocumentsAt urls: [URL]
    ) {
        guard let pick = finishPick(controller) else { return }
        io.async {
            self.respond(pick.result) {
                guard DispatchTime.now() < pick.deadline else { throw FolderError.unavailable }
                guard let url = urls.first else { throw FolderError.revoked }
                return try self.withScope(url) {
                    var info = try self.inspect(url)
                    if pick.purpose.requiresWrite { try self.checkWritable(url) }
                    if case let .vault(writable) = pick.purpose {
                        guard DispatchTime.now() < pick.deadline else { throw FolderError.unavailable }
                        let lease = UUID().uuidString
                        self.selections[lease] = Selection(url: url, writable: writable)
                        info["token"] = lease
                        info["lease"] = lease
                    } else {
                        info["token"] = try self.bookmark(url)
                        guard DispatchTime.now() < pick.deadline else { throw FolderError.unavailable }
                    }
                    return info
                }
            }
        }
    }

    private func operate(_ call: FlutterMethodCall, deadline: Deadline) throws -> Any? {
        guard let args = call.arguments as? [String: Any],
              let token = args["token"] as? String else { throw FolderError.revoked }
        let lease = args["lease"] as? String
        if call.method == "closeSelection" {
            if let lease, lease == token { selections.removeValue(forKey: lease) }
            return nil
        }
        if call.method == "release" {
            guard lease == nil else { throw FolderError.revoked }
            // Forgetting the bookmark in the Dart store releases this grant.
            return nil
        }
        try deadline.check()

        let selection: Selection?
        let root: URL
        let stale: Bool
        if let lease {
            guard lease == token, let current = selections[lease] else { throw FolderError.revoked }
            selection = current
            root = current.url
            stale = false
        } else {
            selection = nil
            let resolved = try resolveBookmark(token)
            root = resolved.url
            stale = resolved.stale
        }

        return try withScope(root) {
            var info = try inspect(root)
            if call.method != "inspect" || stale {
                guard args["accountId"] as? String == info["id"] else { throw FolderError.revoked }
            }
            if stale {
                // The only effect of a stale operation is a renewal request.
                // Dart retries just this channel call after committing the new token.
                guard call.method == "inspect" else { throw FolderError.bookmarkStale }
                try deadline.check()
                do {
                    let renewed = try bookmark(root)
                    let resolved = try resolveBookmark(renewed)
                    guard renewed != token, !resolved.stale else {
                        throw FolderError.revoked
                    }
                    let renewedIdentity = try withScope(resolved.url) { try inspect(resolved.url)["id"] }
                    guard renewedIdentity == info["id"] else { throw FolderError.revoked }
                    info["renewedToken"] = renewed
                } catch {
                    throw FolderError.revoked
                }
                return info
            }
            switch call.method {
            case "inspect":
                return info
            case "persistSelection":
                guard selection?.writable == true else { throw FolderError.revoked }
                try checkWritable(root)
                // The caller has verified the vault and rechecked consent. Until
                // now no bookmark exists for this picker lease.
                try deadline.check()
                return try bookmark(root)
            case "list":
                let page = try list(root, limit: Self.maxEntries, deadline: deadline)
                guard !page.truncated else { throw FolderError.unavailable }
                return page.objects.map(\.wire)
            case "listBounded":
                guard let limit = args["maxObjects"] as? Int, limit > 0 else {
                    throw FolderError.unexpected
                }
                let page = try list(root, limit: min(limit, Self.maxEntries), deadline: deadline)
                return ["objects": page.objects.map(\.wire), "truncated": page.truncated]
            case "create":
                guard selection?.writable != false else { throw FolderError.revoked }
                guard let name = args["name"] as? String,
                      let bytes = args["bytes"] as? FlutterStandardTypedData,
                      args["mimeType"] is String else {
                    throw FolderError.unexpected
                }
                try validateName(name)
                guard bytes.data.count <= byteLimit(name) else { throw FolderError.tooLarge }
                return try coordinate(root, writing: [], deadline: deadline) { folder in
                    guard folder.standardizedFileURL.path == root.standardizedFileURL.path else {
                        throw FolderError.unavailable
                    }
                    let page = try self.children(folder, limit: Self.maxEntries - 1, deadline: deadline)
                    guard !page.truncated,
                          !page.objects.contains(where: { $0.name == name }) else {
                        throw FolderError.unavailable
                    }
                    return try self.withDirectory(folder) { directory in
                        try self.publish(bytes.data, name: name, in: directory, deadline: deadline)
                    }
                }
            case "read":
                guard let id = args["id"] as? String,
                      let maxBytes = args["maxBytes"] as? Int else {
                    throw FolderError.unexpected
                }
                let maxObjects = min(max(args["maxObjects"] as? Int ?? Self.maxEntries, 1), Self.maxEntries)
                let child = try self.child(root, id: id, limit: maxObjects, deadline: deadline)
                let limit = min(maxBytes, byteLimit(child.name))
                guard limit >= 0 else { throw FolderError.tooLarge }
                if child.size > limit { throw FolderError.tooLarge }
                let target = root.appendingPathComponent(child.name, isDirectory: false)
                return try coordinate(target, writing: nil, deadline: deadline) { url in
                    try self.verifyDirectChild(url, root: root, name: child.name)
                    return try self.withDirectory(root) { directory in
                        FlutterStandardTypedData(bytes: try self.read(
                            child, in: directory, maxBytes: limit, deadline: deadline
                        ))
                    }
                }
            case "delete":
                guard selection == nil else { throw FolderError.revoked }
                guard let id = args["id"] as? String else { throw FolderError.unexpected }
                let child = try self.child(root, id: id, limit: Self.maxEntries, deadline: deadline)
                guard child.name.hasSuffix(".bullmeta") else {
                    throw FolderError.notFound
                }
                let target = root.appendingPathComponent(child.name, isDirectory: false)
                try coordinate(target, writing: .forDeleting, deadline: deadline) { url in
                    try self.verifyDirectChild(url, root: root, name: child.name)
                    try self.withDirectory(root) { directory in
                        let descriptor = openat(
                            directory, child.name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0
                        )
                        guard descriptor >= 0 else {
                            throw self.posixError()
                        }
                        defer { _ = Darwin.close(descriptor) }
                        let metadata = try self.descriptorMetadata(descriptor)
                        guard self.matches(child, metadata) else { throw FolderError.notFound }
                        try self.withStagingDirectory(directory, deadline: deadline) { staging in
                            try self.quarantineAndRemove(
                                child.name, from: directory, in: staging,
                                expected: metadata, entry: child, deadline: deadline
                            )
                        }
                    }
                }
                return nil
            default:
                throw FolderError.unexpected
            }
        }
    }

    private func bookmark(_ url: URL) throws -> String {
        // An open-in-place document picker URL already carries the iOS scope.
        // The explicit withSecurityScope bookmark options are macOS-only.
        try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            .base64EncodedString()
    }

    private func resolveBookmark(_ token: String) throws -> (url: URL, stale: Bool) {
        guard let data = Data(base64Encoded: token) else { throw FolderError.revoked }
        var stale = false
        let root: URL
        do {
            root = try URL(
                resolvingBookmarkData: data,
                options: .withoutUI,
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
        } catch {
            throw FolderError.revoked
        }
        return (root, stale)
    }

    private func withScope<T>(_ url: URL, operation: () throws -> T) throws -> T {
        guard url.startAccessingSecurityScopedResource() else { throw FolderError.revoked }
        defer { url.stopAccessingSecurityScopedResource() }
        return try operation()
    }

    private func inspect(_ root: URL) throws -> [String: String] {
        do {
            try verifyDirectory(root)
            let values = try root.resourceValues(forKeys: [
                .localizedNameKey, .documentIdentifierKey, .volumeUUIDStringKey
            ])
            // Use the resolved location rather than the bookmark serialization, which may
            // change each time the user selects the same folder.
            let location: String
            if let volume = values.volumeUUIDString, let document = values.documentIdentifier {
                location = "document:\(volume):\(document)"
            } else {
                location = "path:\(root.standardizedFileURL.path)"
            }
            let identity = SHA256.hash(data: Data(location.utf8))
                .map { String(format: "%02x", $0) }.joined()
            return ["id": identity, "name": values.localizedName ?? root.lastPathComponent]
        } catch {
            if failureCode(error) == "notFound" { throw FolderError.revoked }
            throw error
        }
    }

    private func checkWritable(_ root: URL) throws {
        let values = try root.resourceValues(forKeys: [.isWritableKey])
        // A missing capability is not evidence of a write grant.
        guard values.isWritable == true else { throw FolderError.revoked }
    }

    private func validateName(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..",
              !name.contains("/"), !name.contains("\\"), !name.contains("\0") else {
            throw FolderError.unexpected
        }
    }

    private func verifyDirectChild(_ url: URL, root: URL, name: String) throws {
        guard url.isFileURL, url.lastPathComponent == name,
              url.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path else {
            throw FolderError.unavailable
        }
    }

    private struct Entry {
        let id: String
        let name: String
        let size: Int
        let modifiedMs: Int64

        var wire: [String: Any] {
            ["id": id, "name": name, "size": size, "modifiedMs": modifiedMs]
        }
    }

    private struct Page {
        var objects: [Entry] = []
        var truncated = false
        var downloads: [URL] = []

        mutating func needsDownload(_ url: URL) {
            truncated = true
            if downloads.count < BackupStoragePlugin.maxDownloadRequests, !downloads.contains(url) {
                downloads.append(url)
            }
        }
    }

    private func list(_ root: URL, limit: Int, deadline: Deadline, download: Bool = true) throws -> Page {
        do {
            let page = try coordinate(root, writing: nil, deadline: deadline) { folder in
                guard folder.standardizedFileURL.path == root.standardizedFileURL.path else {
                    throw FolderError.unavailable
                }
                return try self.children(
                    folder, limit: limit, deadline: deadline, includeLocalCandidates: !download
                )
            }
            if download {
                // Do not start a File Provider request inside the coordinator
                // accessor, nor treat the request as proof of availability.
                for url in page.downloads {
                    try deadline.check()
                    do {
                        if (try fileMetadata(url).st_mode & mode_t(S_IFMT)) != mode_t(S_IFREG) {
                            continue
                        }
                    } catch {
                        if failureCode(error) != "notFound" { continue }
                    }
                    try deadline.check()
                    try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                }
            }
            return page
        } catch {
            try deadline.check()
            // A coordinator or provider that cannot list this folder has not
            // established absence. Keep permission errors distinct.
            if failureCode(error) == "permissionRevoked" { throw error }
            return Page(truncated: true)
        }
    }

    private func children(
        _ folder: URL, limit: Int, deadline: Deadline, includeLocalCandidates: Bool = false
    ) throws -> Page {
        let directory = try fileMetadata(folder)
        guard directory.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) else { throw FolderError.revoked }
        // Ubiquity metadata on directories may be absent even after their
        // entries are available. Only positive evidence of a placeholder
        // stops an otherwise valid coordinated enumeration.
        if directory.st_flags & UInt32(SF_DATALESS) != 0 { return Page(truncated: true) }
        var page = Page()
        var examined = 0
        var incomplete = false
        guard let files = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsSubdirectoryDescendants],
            errorHandler: { _, _ in incomplete = true; return false }
        ) else { return Page(truncated: true) }
        while let next = files.nextObject() {
            try deadline.check()
            guard examined < limit, let url = next as? URL else {
                page.truncated = true
                return page
            }
            examined += 1
            let name = url.lastPathComponent
            let placeholder = cloudPlaceholderName(name)
            let candidate = isBackupCandidate(placeholder ?? name)
            do {
                try verifyDirectChild(url, root: folder, name: name)
                let metadata = try fileMetadata(url)
                guard metadata.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { continue }
                if let placeholder {
                    if candidate {
                        try validateName(placeholder)
                        page.needsDownload(folder.appendingPathComponent(placeholder, isDirectory: false))
                    }
                } else if candidate, try needsCloudDownload(url, metadata: metadata) {
                    page.needsDownload(url)
                    // Read-back by ID may still verify a fresh local write
                    // before the provider has settled its download status.
                    if includeLocalCandidates, metadata.st_flags & UInt32(SF_DATALESS) == 0 {
                        page.objects.append(entry(name, metadata))
                    }
                } else {
                    page.objects.append(entry(name, metadata))
                }
            } catch {
                // A metadata error for a relevant file is not proof of absence.
                if candidate { page.truncated = true }
            }
        }
        page.truncated = page.truncated || incomplete
        return page
    }

    private func child(_ root: URL, id: String, limit: Int, deadline: Deadline) throws -> Entry {
        let page = try list(root, limit: limit, deadline: deadline, download: false)
        guard let entry = page.objects.first(where: { $0.id == id }) else {
            throw page.truncated ? FolderError.unavailable : FolderError.notFound
        }
        try validateName(entry.name)
        return entry
    }

    private func cloudPlaceholderName(_ name: String) -> String? {
        guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return nil }
        return String(name.dropFirst().dropLast(".icloud".count))
    }

    private func isBackupCandidate(_ name: String) -> Bool {
        name.hasSuffix("_encrypted_vault.json")
            || (name.hasPrefix("bull-data-") && name.hasSuffix(".bullmeta"))
    }

    private func needsCloudDownload(_ url: URL, metadata: stat) throws -> Bool {
        if metadata.st_flags & UInt32(SF_DATALESS) != 0 { return true }
        let values = try url.resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey
        ])
        return values.isUbiquitousItem == true
            && values.ubiquitousItemDownloadingStatus != .current
    }

    private func entry(_ name: String, _ metadata: stat) -> Entry {
        Entry(
            id: fileIdentity(name, metadata),
            name: name,
            size: Int(metadata.st_size),
            modifiedMs: Int64(metadata.st_mtimespec.tv_sec) * 1000
                + Int64(metadata.st_mtimespec.tv_nsec) / 1_000_000
        )
    }

    private func fileIdentity(_ name: String, _ metadata: stat) -> String {
        // A replacement at the same name must not inherit a write receipt or
        // be deleted as if it were the listed file.
        let birth = metadata.st_birthtimespec
        let modified = metadata.st_mtimespec
        let identity = [
            String(metadata.st_ino), String(metadata.st_gen),
            String(birth.tv_sec), String(birth.tv_nsec),
            String(modified.tv_sec), String(modified.tv_nsec), String(metadata.st_size), name
        ].joined(separator: ":")
        return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func matches(_ child: Entry, _ metadata: stat) -> Bool {
        (metadata.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG)
            && fileIdentity(child.name, metadata) == child.id
    }

    private func byteLimit(_ name: String) -> Int {
        name.hasSuffix("_encrypted_vault.json") ? Self.maxVaultBytes : Self.maxEnvelopeBytes
    }

    private func verifyDirectory(_ url: URL) throws {
        let metadata = try fileMetadata(url)
        guard (metadata.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else { throw FolderError.revoked }
    }

    private func fileMetadata(_ url: URL) throws -> stat {
        guard url.isFileURL else { throw FolderError.revoked }
        var metadata = stat()
        guard let result = url.withUnsafeFileSystemRepresentation({ path in
            path.map { lstat($0, &metadata) }
        }), result == 0 else { throw posixError() }
        return metadata
    }

    private func withDirectory<T>(_ url: URL, operation: (Int32) throws -> T) throws -> T {
        guard let descriptor = url.withUnsafeFileSystemRepresentation({ path in
            path.map { Darwin.open($0, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) }
        }) else { throw FolderError.revoked }
        guard descriptor >= 0 else { throw posixError() }
        defer { _ = Darwin.close(descriptor) }
        return try operation(descriptor)
    }

    private func read(_ child: Entry, in directory: Int32, maxBytes: Int, deadline: Deadline) throws -> Data {
        let descriptor = openat(directory, child.name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0)
        guard descriptor >= 0 else { throw posixError() }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else { throw posixError() }
        guard matches(child, metadata) else { throw FolderError.notFound }
        guard metadata.st_size <= Int64(maxBytes) else { throw FolderError.tooLarge }
        var bytes = Data()
        while true {
            try deadline.check()
            guard let chunk = try handle.read(upToCount: min(8191, maxBytes - bytes.count) + 1),
                  !chunk.isEmpty else { break }
            guard chunk.count <= maxBytes - bytes.count else { throw FolderError.tooLarge }
            bytes.append(chunk)
        }
        return bytes
    }

    private func publish(_ bytes: Data, name: String, in directory: Int32, deadline: Deadline) throws -> [String: Any] {
        try withStagingDirectory(directory, deadline: deadline) { staging in
            try publish(bytes, name: name, from: staging, to: directory, deadline: deadline)
        }
    }

    private func publish(
        _ bytes: Data, name: String, from staging: Int32, to directory: Int32, deadline: Deadline
    ) throws -> [String: Any] {
        let temporary = "write.tmp"
        try deadline.check()
        let descriptor = openat(
            staging, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600)
        )
        guard descriptor >= 0 else { throw posixError() }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        let original = try descriptorMetadata(descriptor)
        var moved = false
        do {
            try deadline.check()
            try handle.write(contentsOf: bytes)
            try deadline.check()
            try handle.synchronize()
            let written = try descriptorMetadata(descriptor)
            let expected = entry(name, written)
            let source = try namedMetadata(temporary, in: staging)
            guard sameFile(original, source), matches(expected, source) else { throw FolderError.unavailable }
            // Keep the descriptor open across publication so its inode cannot
            // be reused. Check the source and the result, not just the name.
            try moveExclusively(temporary, from: staging, to: name, in: directory, deadline: deadline)
            moved = true
            let destination = try namedMetadata(name, in: directory)
            guard sameFile(original, destination), matches(expected, destination) else {
                throw FolderError.unavailable
            }
            return expected.wire
        } catch {
            if !moved {
                // A replacement is preserved (possibly in quarantine). Never
                // unlink the staged name on the strength of having created it.
                try? quarantineAndRemove(
                    temporary, from: staging, in: staging, expected: original, deadline: deadline
                )
            }
            throw error
        }
    }

    private func quarantineAndRemove(
        _ name: String, from directory: Int32, in staging: Int32, expected: stat,
        entry: Entry? = nil, deadline: Deadline
    ) throws {
        let quarantined = "quarantine-\(UUID().uuidString)"
        try moveExclusively(name, from: directory, to: quarantined, in: staging, deadline: deadline)
        let captured = try namedMetadata(quarantined, in: staging)
        guard sameFile(expected, captured), entry.map({ matches($0, captured) }) != false else {
            // Put a replacement back only if its old name is still free.
            // Otherwise leave it in quarantine for recovery.
            try? moveExclusively(quarantined, from: staging, to: name, in: directory, deadline: deadline)
            throw FolderError.unavailable
        }
        try deadline.check()
        guard unlinkat(staging, quarantined, 0) == 0 else { throw posixError() }
    }

    private func moveExclusively(
        _ source: String, from directory: Int32, to target: String, in destination: Int32,
        deadline: Deadline
    ) throws {
        try deadline.check()
        guard renameatx_np(directory, source, destination, target, UInt32(RENAME_EXCL)) == 0 else {
            throw posixError()
        }
    }

    private func withStagingDirectory<T>(
        _ directory: Int32, deadline: Deadline, operation: (Int32) throws -> T
    ) throws -> T {
        let name = ".bull-backup-\(UUID().uuidString).tmp"
        try deadline.check()
        guard mkdirat(directory, name, mode_t(0o700)) == 0 else { throw posixError() }
        let staging = openat(directory, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC, 0)
        guard staging >= 0 else { throw posixError() }
        defer { _ = Darwin.close(staging) }
        let pinned = try descriptorMetadata(staging)
        guard pinned.st_uid == geteuid(), (pinned.st_mode & mode_t(0o077)) == 0 else {
            throw FolderError.unavailable
        }
        defer {
            if let named = try? namedMetadata(name, in: directory), sameFile(pinned, named),
               (try? deadline.check()) != nil {
                // Only removes an empty directory; never recurse into quarantine.
                _ = unlinkat(directory, name, AT_REMOVEDIR)
            }
        }
        return try operation(staging)
    }

    private func descriptorMetadata(_ descriptor: Int32) throws -> stat {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else { throw posixError() }
        return metadata
    }

    private func namedMetadata(_ name: String, in directory: Int32) throws -> stat {
        var metadata = stat()
        guard fstatat(directory, name, &metadata, AT_SYMLINK_NOFOLLOW) == 0 else { throw posixError() }
        return metadata
    }

    private func sameFile(_ left: stat, _ right: stat) -> Bool {
        left.st_dev == right.st_dev && left.st_ino == right.st_ino
    }

    private func posixError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: nil)
    }

    private func coordinate<T>(
        _ url: URL,
        writing: NSFileCoordinator.WritingOptions?,
        deadline: Deadline,
        operation: @escaping (URL) throws -> T
    ) throws -> T {
        try deadline.check()
        let coordinator = NSFileCoordinator(filePresenter: nil)
        let cancellation = DispatchWorkItem { coordinator.cancel() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: deadline.end, execute: cancellation)
        defer { cancellation.cancel() }
        var failure: NSError?
        var outcome: Result<T, Error>?
        let accessor: (URL) -> Void = { coordinated in
            outcome = Result {
                try deadline.check()
                return try operation(coordinated)
            }
        }
        if let writing {
            coordinator.coordinate(writingItemAt: url, options: writing, error: &failure, byAccessor: accessor)
        } else {
            coordinator.coordinate(readingItemAt: url, options: [], error: &failure, byAccessor: accessor)
        }
        try deadline.check()
        if let failure { throw failure }
        guard let outcome else { throw FolderError.unavailable }
        return try outcome.get()
    }

    private func respond(_ result: @escaping FlutterResult, operation: () throws -> Any?) {
        let response: Any?
        do {
            response = try operation()
        } catch {
            response = FlutterError(code: failureCode(error), message: nil, details: nil)
        }
        DispatchQueue.main.async { result(response) }
    }

    private func failureCode(_ error: Error) -> String {
        if let folder = error as? FolderError { return folder.rawValue }
        let native = error as NSError
        if native.domain == NSCocoaErrorDomain {
            switch CocoaError.Code(rawValue: native.code) {
            case .fileWriteOutOfSpace: return "quotaExceeded"
            case .fileReadNoPermission, .fileWriteNoPermission: return "permissionRevoked"
            case .fileNoSuchFile, .fileReadNoSuchFile: return "notFound"
            default: break
            }
        }
        if native.domain == NSPOSIXErrorDomain {
            switch native.code {
            case Int(ENOSPC), Int(EDQUOT): return "quotaExceeded"
            case Int(EACCES), Int(EPERM), Int(EROFS): return "permissionRevoked"
            case Int(ENOENT), Int(ELOOP), Int(EISDIR): return "notFound"
            default: break
            }
        }
        if let underlying = native.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying !== native {
            return failureCode(underlying)
        }
        return "unavailable"
    }

    private enum FolderError: String, Error {
        case revoked = "permissionRevoked"
        case bookmarkStale
        case notFound
        case tooLarge
        case unavailable
        case unexpected
    }
}
