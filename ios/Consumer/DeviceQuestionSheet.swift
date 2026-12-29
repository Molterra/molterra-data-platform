import SwiftUI

struct DeviceQuestionSheet: View {
    @EnvironmentObject private var account: ParticipantAccount
    @Environment(\.dismiss) private var dismiss
    @State private var topic: DecisionTopic?
    @State private var question = ""
    @State private var request: UUID?
    @State private var answer: DeviceAnswer?
    @State private var session: UUID?
    @State private var error: String?
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Heading("Ask on this iPhone")
                    if let answer {
                        Label("Apple on-device model", systemImage: "iphone").font(.headline)
                        Text(verbatim: answer.text).lineSpacing(3)
                        Text("AI can make mistakes. Check prices and availability directly.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Divider()
                        Text("Keep this in your history?").font(.headline)
                        Text("Save the topic, model and time \(account.history.persistent ? "for 30 days" : "until you quit or sign out"). Your question and answer disappear when you close this sheet.")
                        Action("Save \(answer.topic.rawValue) privately") {
                            guard let session else { return }
                            do {
                                try account.saveAnswer(answer, session: session)
                                dismiss()
                            } catch { self.error = "Couldn’t save this step. Please try again." }
                        }
                        Text("Research earns no credit. You can link a purchase later.").font(.footnote).foregroundStyle(.secondary)
                    } else if DeviceAnswer.available {
                        Text("Compare options with Apple’s on-device model. Your question stays on this iPhone.")
                            .foregroundStyle(Color.explanation)
                        Picker("Topic", selection: $topic) {
                            Text("Choose a topic").tag(nil as DecisionTopic?)
                            ForEach(DecisionTopic.allCases, id: \.self) { topic in
                                Label(topic.rawValue, systemImage: topic.icon).tag(Optional(topic))
                            }
                        }.pickerStyle(.menu).disabled(request != nil)
                        TextField("How do I pick a quiet hotel?", text: $question, axis: .vertical)
                            .focused($typing).lineLimit(3...6).padding(16)
                            .background(Color.tile, in: RoundedRectangle(cornerRadius: 16))
                            .onChange(of: question) { question = String(question.prefix(300)) }
                            .disabled(request != nil)
                        if request != nil {
                            ProgressView("Thinking on this iPhone…")
                        } else {
                            Action("Ask privately") {
                                typing = false
                                error = nil
                                session = account.historySession
                                request = UUID()
                            }.disabled(topic == nil || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    } else {
                        Text("This needs Apple Intelligence enabled and ready on a supported iPhone with iOS 26 or later.")
                        Text("You can still check in after using another assistant. We’ll label that source as reported by you.")
                            .foregroundStyle(Color.explanation)
                    }
                    if let error { Text(error).foregroundStyle(.red) }
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar { Button("Close") { dismiss() } }
            .task(id: request) {
                guard let id = request, let topic else { return }
                defer { if request == id { request = nil } }
                do {
                    let result = try await DeviceAnswer.ask(question, topic: topic)
                    guard !Task.isCancelled, id == request, session == account.historySession else { return }
                    question = ""
                    answer = result
                } catch {
                    if !Task.isCancelled { self.error = "No answer available. Try another shopping question." }
                }
            }
        }.tint(.primary)
    }
}
