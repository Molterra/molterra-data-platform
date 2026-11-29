import Foundation

enum NoteExport {
    static func timestamp(_ milliseconds: Int) -> String {
        let seconds = max(0, milliseconds) / 1000
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    static func text(_ note: CallNote) -> String {
        var parts = [note.headline]
        if !note.attendees.isEmpty { parts.append(note.attendees.joined(separator: " · ")) }
        if let tldr = note.tldr, !tldr.isEmpty { parts.append(tldr) }
        for section in note.sections {
            let bullets = section.bullets.map { bullet in
                let reference = [bullet.atMs.map { " [\(timestamp($0))]" }, bullet.cite.map { " [\($0)]" }].compactMap { $0 }.joined()
                return "• \(bullet.text)\(reference)"
            }
            parts.append(([section.title] + bullets).joined(separator: "\n"))
        }
        parts += note.callouts.map { "\($0.lead)\n\($0.text)" }
        if !note.leftOpen.isEmpty {
            parts.append((["Left open"] + note.leftOpen.map { item in
                "• \(item.text)" + (item.atMs.map { " [\(timestamp($0))]" } ?? "")
            }).joined(separator: "\n"))
        }
        if !note.sources.isEmpty {
            parts.append((["Sources"] + note.sources.map { source in
                var reference = [source.label]
                if let locator = source.locator, !locator.isEmpty { reference.append(locator) }
                if let url = APIQuery.safeLink(source.url) { reference.append(url.absoluteString) }
                reference += source.lines.map { line in
                    [line.head, line.body].compactMap { $0 }.joined(separator: "\n")
                }
                return reference.joined(separator: "\n")
            }).joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }
    static func transcript(title: String, segments: [Segment]) -> String {
        ([title] + segments.filter(\.isFinal).map { segment in
            "[\(timestamp(segment.startMs))]" + (segment.speaker.map { " \($0)" } ?? "") + "\n\(segment.text)"
        }).joined(separator: "\n\n")
    }
}
