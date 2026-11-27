import Foundation
import Testing

@testable import Tinycast

extension AISuite.AIProviderTests {
    // MARK: Claude CLI

    @Test func claudeIsHandedTheWebToolsOnlyWhenAsked() {
        #expect(ClaudeWebTools.builtIns(offered: true) == "WebSearch,WebFetch")
        #expect(ClaudeWebTools.builtIns(offered: false).isEmpty)
    }

    @Test func aWebOnlyTurnPreAllowsBothToolsRefusesTheRestAndTakesTheReadersCap() {
        #expect(
            ClaudeWebTools.arguments(rounds: 25, withServers: false) == [
                "--allowedTools", "WebSearch,WebFetch", "--permission-mode", "dontAsk",
                "--max-turns", "25"
            ])
    }

    @Test func unlimitedRoundsPassNoCapAtAll() {
        #expect(!ClaudeWebTools.arguments(rounds: nil, withServers: false).contains("--max-turns"))
    }

    @Test func withServersArmedTheMCPFlagsKeepThePermissionModeAndTheCap() {
        #expect(
            ClaudeWebTools.arguments(rounds: 25, withServers: true) == [
                "--allowedTools", "WebSearch,WebFetch"
            ])
    }

    @Test func theClaudeCommandOffersTheWebSearchSwitch() {
        #expect(AIModelCapabilities.claudeCommand.webSearch)
    }

    @Test(arguments: [
        ("https://www.rust-lang.org/", "www.rust-lang.org"),
        ("https://example.com/a/b?utm=1#top", "example.com/a/b"),
        ("not an address", "not an address")
    ])
    func aFetchedPageIsNamedByHostAndPathAndNeverByItsQueryOrFragment(_ address: String, _ title: String) {
        #expect(ClaudeWebTools.fetchTitle(address) == title)
    }

    @Test func anAbsentAddressIsNamedAsNothing() {
        #expect(ClaudeWebTools.fetchTitle(nil).isEmpty)
    }

    @Test func aVeryLongAddressStaysOneLine() {
        let title = ClaudeWebTools.fetchTitle("https://example.com/" + String(repeating: "a", count: 200))
        #expect(title.count <= AIToolServerRow.maxNameLength + 1)
    }

    // MARK: Claude CLI frames

    /// Frames are the shapes a real `claude -p` turn printed, with only the ids shortened.
    private static let webSearchCall = Data(
        #"""
        {"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_s",\#
        "name":"WebSearch","input":{"query":"swift 6"}}]}}
        """#.utf8)

    private static let webFetchCall = Data(
        #"""
        {"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_f",\#
        "name":"WebFetch","input":{"url":"https://www.rust-lang.org/","prompt":"heading"}}]}}
        """#.utf8)

    private static let webAnswers = Data(
        #"""
        {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"toolu_f",\#
        "content":"ok"},{"type":"tool_result","tool_use_id":"toolu_s","is_error":true,\#
        "content":"no"}]}}
        """#.utf8)

    @Test func aWebSearchCallOpensASearchRowAndNamesItsCallForTheRunner() {
        let frame = InstalledAIStreamDecoder.decode(Self.webSearchCall, kind: .claude)
        #expect(frame.events == [.searching("swift 6")])
        #expect(frame.searchCallIDs == ["toolu_s"])
    }

    @Test func aWebFetchCallIsAToolRowLedByThePageAndNeverASearch() {
        let frame = InstalledAIStreamDecoder.decode(Self.webFetchCall, kind: .claude)
        #expect(
            frame.events == [
                .toolCall(id: "toolu_f", origin: ClaudeWebTools.origin, title: "www.rust-lang.org")
            ])
        #expect(frame.searchCallIDs.isEmpty)
    }

    @Test func resultsComeBackInWhateverOrderTheyFinishEachNamedByItsOwnCall() {
        let frame = InstalledAIStreamDecoder.decode(Self.webAnswers, kind: .claude)
        #expect(
            frame.events == [
                .toolResult(id: "toolu_f", isError: false), .toolResult(id: "toolu_s", isError: true)
            ])
        #expect(frame.answeredCallIDs == ["toolu_f", "toolu_s"])
    }

    @Test func grokSharesTheFrameShapeButNeverTheWebTools() {
        #expect(InstalledAIStreamDecoder.decode(Self.webSearchCall, kind: .grok).events.isEmpty)
        #expect(InstalledAIStreamDecoder.decode(Self.webAnswers, kind: .grok).events.isEmpty)
    }

    @Test func aServersCallIsARowOnlyOnATurnThatArmedOne() {
        let call = Data(
            #"""
            {"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_m",\#
            "name":"mcp__files__read","input":{}}]}}
            """#.utf8)
        #expect(InstalledAIStreamDecoder.decode(call, kind: .claude).events.isEmpty)
    }

    // MARK: Anthropic API

    private static let anthropicOwnEndpoint = AIHTTPConfiguration(
        provider: .anthropic, baseURL: URL(string: "https://api.anthropic.com")!, model: "claude")
    private static let question = [AIMessage(role: .user, text: "news?")]

    private static func serverTools(
        _ request: AIRequest, configuration: AIHTTPConfiguration = anthropicOwnEndpoint
    ) -> [[String: Any]] {
        (AIRequestBody.make(request, configuration: configuration)["tools"] as? [[String: Any]]) ?? []
    }

    @Test func withTheSwitchAnthropicIsHandedItsTwoServerToolsInTheirBasicVersions() {
        let tools = Self.serverTools(AIRequest(messages: Self.question, webSearch: true))
        #expect(tools.map { $0["type"] as? String } == ["web_search_20250305", "web_fetch_20250910"])
        #expect(tools.map { $0["name"] as? String } == ["web_search", "web_fetch"])
    }

    @Test func eachServerToolIsCappedInUsesAndAFetchedPageInSize() {
        let tools = Self.serverTools(AIRequest(messages: Self.question, webSearch: true))
        #expect(tools.allSatisfy { $0["max_uses"] as? Int == 5 })
        #expect(tools.last?["max_content_tokens"] as? Int == 25_000)
    }

    @Test func aReadersOwnToolsKeepTheirShapeBesideTheServers() {
        let tool = AITool(
            name: "fs__read", description: "Reads a file.",
            parameters: .object(["type": .string("object")]), origin: "Files", title: "read")
        let tools = Self.serverTools(
            AIRequest(messages: Self.question, webSearch: true, tools: [tool]))
        #expect(tools.count == 3)
        #expect(tools.first?["name"] as? String == "fs__read")
        #expect(tools.first?["input_schema"] != nil)
    }

    @Test func anOpenAIShapedVendorIsNeverSentAFieldItDoesNotDefine() {
        let body = AIRequestBody.make(
            AIRequest(messages: Self.question, webSearch: true),
            configuration: AIHTTPConfiguration(
                provider: .openAI, baseURL: URL(string: "https://gateway.example/v1")!, model: "m"))
        #expect(body["tools"] == nil)
        #expect(body["plugins"] == nil)
    }

    @Test(arguments: [
        (baseURL: nil as String?, searches: true),
        (baseURL: " https://api.anthropic.com " as String?, searches: true),
        (baseURL: "https://gateway.example" as String?, searches: false)
    ])
    func anthropicsOwnEndpointSearchesAndAGatewayInFrontOfItIsNeverSentTheTools(
        _ route: (baseURL: String?, searches: Bool)
    ) {
        let connection = AIConnection(provider: .anthropic, baseURL: route.baseURL, models: ["claude"])
        #expect(connection.capabilities(for: "claude").webSearch == route.searches)
    }

    // MARK: Anthropic stream

    /// The shapes are the ones Anthropic documents for streaming web search and web fetch.
    @Test func aSearchAndAFetchBecomeTheirRowsInOrderAndACitationFollowsItsBlock() throws {
        var decoder = AIStreamDecoder(shape: .anthropic)
        let stream = Data(
            #"""
            data: {"type":"message_start","message":{"usage":{"input_tokens":4}}}

            data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}

            data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Looking."}}

            data: {"type":"content_block_stop","index":0}

            data: {"type":"content_block_start","index":1,\#
                "content_block":{"type":"server_tool_use","id":"srvtoolu_1","name":"web_search"}}

            data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"que"}}

            data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"ry\":\"swift 6\"}"}}

            data: {"type":"content_block_stop","index":1}

            data: {"type":"content_block_start","index":2,"content_block":{\#
                "type":"web_search_tool_result","tool_use_id":"srvtoolu_1",\#
                "content":[{"type":"web_search_result","title":"Swift","url":"https://swift.org"}]}}

            data: {"type":"content_block_stop","index":2}

            data: {"type":"content_block_start","index":3,\#
                "content_block":{"type":"server_tool_use","id":"srvtoolu_2","name":"web_fetch"}}

            data: {"type":"content_block_delta","index":3,\#
                "delta":{"type":"input_json_delta","partial_json":"{\"url\":\"https://swift.org/blog/\"}"}}

            data: {"type":"content_block_stop","index":3}

            data: {"type":"content_block_start","index":4,"content_block":{\#
                "type":"web_fetch_tool_result","tool_use_id":"srvtoolu_2","content":{\#
                "type":"web_fetch_result","url":"https://swift.org/blog/","content":{\#
                "type":"document","source":{"type":"text","media_type":"text/plain","data":"Hi"}}}}}

            data: {"type":"content_block_stop","index":4}

            data: {"type":"content_block_start","index":5,"content_block":{"type":"text","text":""}}

            data: {"type":"content_block_delta","index":5,"delta":{"type":"text_delta","text":"Done."}}

            data: {"type":"content_block_delta","index":5,"delta":{"type":"citations_delta",\#
                "citation":{"type":"web_search_result_location","url":"https://swift.org",\#
                "title":"Swift","cited_text":"x","encrypted_index":"abc"}}}

            data: {"type":"content_block_stop","index":5}

            data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":9}}

            data: {"type":"message_stop"}


            """#.utf8)
        var events = try decoder.feed(stream)
        events += try decoder.finish()
        let visible = events.filter {
            switch $0 {
            case .usage, .finished: false
            default: true
            }
        }
        #expect(
            visible == [
                .text("Looking."), .searching(nil), .searched("swift 6"),
                .toolCall(id: "srvtoolu_2", origin: ClaudeWebTools.origin, title: "swift.org/blog/"),
                .toolResult(id: "srvtoolu_2", isError: false), .text("Done."),
                .text(" ([swift.org](https://swift.org))")
            ])
        #expect(events.last == .finished)
    }

    @Test func aFetchTheAPICouldNotMakeIsAFailedRowAndItsErrorObjectStillDecodes() throws {
        var decoder = AIStreamDecoder(shape: .anthropic)
        let refusal = Data(
            #"""
            data: {"type":"content_block_start","index":0,"content_block":{\#
                "type":"web_fetch_tool_result","tool_use_id":"srvtoolu_3","content":{\#
                "type":"web_fetch_tool_result_error","error_code":"url_not_accessible"}}}


            """#.utf8)
        #expect(try decoder.feed(refusal) == [.toolResult(id: "srvtoolu_3", isError: true)])
    }

    @Test func aServerCallAndAClientCallStreamingSideBySideNeverSwapTheirArguments() throws {
        var decoder = AIStreamDecoder(shape: .anthropic)
        let stream = Data(
            #"""
            data: {"type":"content_block_start","index":0,\#
                "content_block":{"type":"server_tool_use","id":"srvtoolu_4","name":"web_search"}}

            data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_1","name":"fs__read"}}

            data: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\"query\":\"q\"}"}}

            data: {"type":"content_block_delta","index":1,\#
                "delta":{"type":"input_json_delta","partial_json":"{\"path\":\"/tmp\"}"}}

            data: {"type":"content_block_stop","index":0}

            data: {"type":"content_block_stop","index":1}

            data: {"type":"content_block_start","index":2,\#
                "content_block":{"type":"web_search_tool_result","content":[]}}

            data: {"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":2}}


            """#.utf8)
        let events = try decoder.feed(stream)
        #expect(events.contains(.searched("q")))
        #expect(
            events.contains(
                .toolCallRequested(
                    AIToolCall(id: "toolu_1", name: "fs__read", arguments: #"{"path":"/tmp"}"#))))
    }

    @Test func aPausedTurnFailsWithAReasonRatherThanEndingAsThoughItHadFinished() {
        var decoder = AIStreamDecoder(shape: .anthropic)
        let pause = Data(
            #"""
            data: {"type":"message_delta","delta":{"stop_reason":"pause_turn"},"usage":{"output_tokens":2}}


            """#.utf8)
        let error = #expect(throws: AIProviderError.self) { _ = try decoder.feed(pause) }
        #expect(error?.errorDescription?.contains("paused") == true)
        #expect(decoder.isTerminal)
    }
}
