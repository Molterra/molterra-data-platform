import Foundation
import CryptoKit
import PDFKit
import Vision
import UniformTypeIdentifiers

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
