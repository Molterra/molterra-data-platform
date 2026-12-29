import Foundation
import CryptoKit
import PDFKit
import Vision

/// These values stay in memory for the current app session. The network receives
/// only a category selected in the ordinary purchase review.
struct LocalReceipt: Identifiable, Equatable {
    let id: Data
    let name: String
    let choices: [PurchaseCategory]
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
            var error: NSError?
            var bytes: Data?
            NSFileCoordinator().coordinate(readingItemAt: file, options: .withoutChanges, error: &error) { local in
                guard let meta = try? local.resourceValues(forKeys: keys),
                      meta.isRegularFile == true, meta.isSymbolicLink != true,
                      let size = meta.fileSize, (1...8_388_608).contains(size),
                      let handle = try? FileHandle(forReadingFrom: local) else { return }
                defer { try? handle.close() }
                bytes = try? handle.read(upToCount: size)
            }
            guard error == nil, let bytes else { result.skipped += 1; continue }
            let id = Data(SHA256.hash(data: bytes))
            guard known.insert(id).inserted else { continue }
            let choices: [PurchaseCategory]
            if let last = previous.first(where: { $0.id == id }) {
                choices = last.choices
            } else {
                let text = autoreleasepool { () -> String? in
                    switch file.pathExtension.lowercased() {
                    case "txt": return String(data: bytes.prefix(32_768), encoding: .utf8)
                    case "pdf":
                        guard let pdf = PDFDocument(data: bytes), !pdf.isLocked, let page = pdf.page(at: 0) else { return nil }
                        let text = page.string ?? ""
                        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
                        #if os(iOS)
                        if let image = page.thumbnail(of: CGSize(width: 1500, height: 2100), for: .mediaBox).cgImage {
                            return try? recognize(image)
                        }
                        #endif
                        return nil
                    default: return try? readPicture(bytes)
                    }
                }
                guard let text, !text.isEmpty else { result.skipped += 1; continue }
                choices = PurchaseCategory.suggestions(in: String(text.prefix(32_768)))
            }
            result.receipts.append(LocalReceipt(id: id, name: file.lastPathComponent, choices: choices))
        }
        return result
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
