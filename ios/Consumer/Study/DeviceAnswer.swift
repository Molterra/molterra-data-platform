import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Ephemeral. Only a successful on-device generation can produce one.
/// This establishes locally that a model returned text, never that it was
/// correct, influenced a decision, or was a response from another app.
struct DeviceAnswer {
    let id = UUID()
    let topic: DecisionTopic
    let text: String

    private init(topic: DecisionTopic, text: String) {
        self.topic = topic
        self.text = text
    }

    static var available: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    enum Failure: Error { case unavailable, empty }

    static func ask(_ question: String, topic: DecisionTopic) async throws -> Self {
        let input = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, input.count <= 300 else { throw Failure.empty }
        try Task.checkCancellation()
        #if canImport(FoundationModels)
        if #available(iOS 26, macOS 26, *), available {
            let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: """
            Help compare everyday shopping or travel choices. Give three short practical criteria \
            in plain English. Do not claim live availability, prices or specific offers. \
            Decline unrelated questions and requests for medical, financial or legal advice.
            """)
            let response = try await session.respond(to: "The selected topic is \(topic.rawValue).\n\(input)")
            try Task.checkCancellation()
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw Failure.empty }
            return Self(topic: topic, text: text)
        }
        #endif
        throw Failure.unavailable
    }
}
