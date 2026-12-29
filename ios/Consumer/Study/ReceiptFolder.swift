import Foundation
import CryptoKit
import PDFKit
import Vision
import UniformTypeIdentifiers

/// Only a bookmark to a user-selected folder survives a session. A separate
/// key and file per account keep provider URLs and access off the server.
struct FolderAccess {
    private let file: URL
    private let key: SymmetricKey

    init(directory: URL, scope: Data) throws {
        guard scope.count == 32 else { throw AccountError.invalid }
        var root = directory.appendingPathComponent("ReceiptAccess", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try root.setResourceValues(flags)
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: scope),
            info: Data("receipt-folder-v1".utf8), outputByteCount: 32)
        file = root.appendingPathComponent(SHA256.hash(data: scope).map { String(format: "%02x", $0) }.joined())
    }

    func remember(_ url: URL) throws {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        guard let data = try AES.GCM.seal(bookmark, using: key).combined else { throw AccountError.unavailable }
        try data.write(to: file, options: [.atomic, .completeFileProtection])
    }

    func restore() throws -> URL? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: file))
        let bookmark = try AES.GCM.open(box, using: key)
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil,
                          bookmarkDataIsStale: &stale)
        guard !stale, url.isFileURL else { throw AccountError.invalid }
        return url
    }

    func forget() throws {
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }
}

/// These values stay in memory for the current app session. The network receives
/// only a category selected in the ordinary purchase review.
struct LocalReceipt: Identifiable, Equatable {
    let id: Data
    let name: String
    let choices: [PurchaseCategory]
    var draft: DecisionDraft = DecisionDraft()
}

struct ReceiptFolder {
    struct Scan {
        var receipts: [LocalReceipt] = []
        var skipped = 0
    }

    // Coordinate reads with Files providers, never descend into subfolders or
    // follow links. Bound each pass so selecting a large folder is recoverable.
    static func scan(_ root: URL, previous: [LocalReceipt], reviewed: Set<Data>) async throws -> Scan {
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]).filter { ["jpg", "jpeg", "png", "heic", "pdf", "txt"].contains($0.pathExtension.lowercased()) }
        var result = Scan()
        var known = reviewed
        for file in files.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            try Task.checkCancellation()
            guard result.receipts.count < 20 else { result.skipped += 1; continue }
            guard let bytes = try? readFile(file) else { result.skipped += 1; continue }
            let id = Data(SHA256.hash(data: bytes))
            guard known.insert(id).inserted else { continue }
            let choices: [PurchaseCategory]
            let draft: DecisionDraft
            if let last = previous.first(where: { $0.id == id }) {
                choices = last.choices
                draft = last.draft
            } else {
                let text = autoreleasepool { try? extract(bytes, extension: file.pathExtension.lowercased()) }
                guard let text, !text.isEmpty else { result.skipped += 1; continue }
                choices = PurchaseCategory.suggestions(in: String(text.prefix(32_768)))
                draft = .suggest(text, fingerprint: id)
            }
            result.receipts.append(LocalReceipt(id: id, name: file.lastPathComponent, choices: choices, draft: draft))
        }
        return result
    }

    static func importOne(_ url: URL) async throws -> DecisionDraft {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
        let suffix = type?.conforms(to: .plainText) == true ? "txt" : url.pathExtension.lowercased()
        return try await interpret(readFile(url), extension: suffix)
    }

    private static func readFile(_ url: URL) throws -> Data {
        var error: NSError?
        var bytes: Data?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { local in
            guard let values = try? local.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let handle = try? FileHandle(forReadingFrom: local) else { return }
            defer { try? handle.close() }
            bytes = try? handle.read(upToCount: 8_388_609)
        }
        guard error == nil, let bytes, (1...8_388_608).contains(bytes.count) else { throw AccountError.invalid }
        return bytes
    }

    static func interpret(_ bytes: Data, extension suffix: String = "image") async throws -> DecisionDraft {
        guard (1...8_388_608).contains(bytes.count) else { throw AccountError.invalid }
        return .suggest(try extract(bytes, extension: suffix), fingerprint: Data(SHA256.hash(data: bytes)))
    }

    private static func extract(_ bytes: Data, extension suffix: String) throws -> String {
        let text: String
        switch suffix {
        case "txt", "text", "md":
            guard let content = String(data: bytes.prefix(32_768), encoding: .utf8) else { throw AccountError.invalid }
            text = content
        case "pdf":
            guard let pdf = PDFDocument(data: bytes), !pdf.isLocked, let page = pdf.page(at: 0) else { throw AccountError.invalid }
            var content = page.string ?? ""
            #if os(iOS)
            if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let image = page.thumbnail(of: CGSize(width: 1500, height: 2100), for: .mediaBox).cgImage {
                content = try recognize(image)
            }
            #endif
            text = content
        default: text = try readPicture(bytes)
        }
        return text
    }

    static func readPicture(_ data: Data) throws -> String {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2300
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw AccountError.invalid
        }
        return try recognize(image)
    }

    private static func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
    }
}
