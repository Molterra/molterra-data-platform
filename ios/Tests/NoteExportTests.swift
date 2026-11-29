import XCTest
@testable import MolterraMobileCore

final class NoteExportTests: XCTestCase {
    func testSharedNotePreservesSourceWordsAndReferences() throws {
        let data = Data("""
        {"headline":"Client visit","status":"ready","attendees":["Dana","Alex"],
         "tldr":"Pilot starts Monday.","sections":[{"title":"Agreed","bullets":[
         {"text":"Dana said: ‘Budget is $25,000.’","at_ms":12000,"cite":"Pilot brief, page 2"}]}],
         "callouts":[],"left_open":[{"text":"Confirm delivery date.","at_ms":93000}],
         "sources":[{"label":"Pilot brief","url":"https://example.com/brief","lines":[]},
         {"label":"Onsite visit","locator":"Sep 18, 0:12","lines":[{"head":"Dana","body":"Budget is proposed, not approved.","hot":true}]}]}
        """.utf8)
        let note = try Wire.decoder().decode(CallNote.self, from: data)
        let text = NoteExport.text(note)
        XCTAssertTrue(text.contains("Dana said: ‘Budget is $25,000.’ [0:12] [Pilot brief, page 2]"))
        XCTAssertTrue(text.contains("Dana · Alex"))
        XCTAssertTrue(text.contains("Left open\n• Confirm delivery date. [1:33]"))
        XCTAssertTrue(text.contains("Pilot brief\nhttps://example.com/brief"))
        XCTAssertTrue(text.contains("Onsite visit\nSep 18, 0:12\nDana\nBudget is proposed, not approved."))
    }
    func testTranscriptSharingExcludesInterimSpeechAndKeepsSpeakerAndTimestamp() {
        let segments = [
            Segment(id: UUID(), text: "Unconfirmed", startMs: 0, speaker: nil, isFinal: false),
            Segment(id: UUID(), text: "The signed price is $25,000.", startMs: 65000, speaker: "Dana", isFinal: true)
        ]
        XCTAssertEqual(NoteExport.transcript(title: "Client visit", segments: segments), "Client visit\n\n[1:05] Dana\nThe signed price is $25,000.")
    }
}
