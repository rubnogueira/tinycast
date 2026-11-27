import Foundation
import Testing

@testable import Tinycast

extension AISuite {
    @Suite("Lazy transcript")
    struct ChatTranscriptLazyPolicyTests {
        private static let plain = ChatMessage(role: .user, text: "Hi")

        private static func reply(searches: Int = 0, reasoning: Int = 0) -> ChatMessage {
            ChatMessage(
                role: .assistant, text: "An answer.",
                searches: (0..<searches).map {
                    ChatSearch(query: "q\($0)", isComplete: true, textOffset: 0, sequence: $0)
                },
                reasoning: (0..<reasoning).map { _ in
                    ChatReasoning(text: "t", textOffset: 0, duration: 1)
                })
        }

        private static func weight(_ message: ChatMessage) -> Int {
            ChatTranscriptLazyPolicy.weight(of: message)
        }

        // MARK: Weight

        @Test func everySearchRowIsWorkSoAResearchedReplyWeighsMoreThanAPlainOne() {
            #expect(Self.weight(Self.reply(searches: 4)) > Self.weight(Self.reply()))
        }

        @Test func aReasoningBlockIsARowToo() {
            #expect(Self.weight(Self.reply(reasoning: 3)) > Self.weight(Self.reply()))
        }

        @Test func aLongMessageWeighsMoreThanAShortOne() {
            let long = ChatMessage(role: .user, text: String(repeating: "x", count: 12_000))
            #expect(Self.weight(long) > Self.weight(Self.plain))
        }

        // MARK: Where the eager rows start

        @Test func aChatThatBuildsInABlinkIsBuiltWhole() {
            let short = (0..<8).flatMap { _ in [Self.plain, Self.reply()] }
            #expect(ChatTranscriptLazyPolicy.eagerStart(in: short) == 0)
        }

        @Test func noMessagesLeaveNothingLazy() {
            #expect(ChatTranscriptLazyPolicy.eagerStart(in: []) == 0)
        }

        @Test func aChatOfManyResearchedRepliesLeavesItsOlderMessagesLazy() {
            let start = ChatTranscriptLazyPolicy.eagerStart(in: Self.heavy)
            #expect(start > 0)
        }

        @Test func theNewestMessageIsAlwaysBuiltUpFront() {
            let start = ChatTranscriptLazyPolicy.eagerStart(in: Self.heavy)
            #expect(start < Self.heavy.count)
        }

        @Test func theEagerRowsFillTheirBudgetAndStopAtTheMessageThatFillsIt() {
            let start = ChatTranscriptLazyPolicy.eagerStart(in: Self.heavy)
            let spent = Self.heavy[start...].reduce(0) { $0 + Self.weight($1) }
            #expect(spent >= ChatTranscriptLazyPolicy.eagerBudget)
            #expect(spent - Self.weight(Self.heavy[start]) < ChatTranscriptLazyPolicy.eagerBudget)
        }

        private static let heavy = (0..<9).flatMap { _ in
            [plain, reply(searches: 8, reasoning: 4)]
        }
    }
}
