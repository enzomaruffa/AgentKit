import XCTest
@testable import AgentKit

final class AgentKitTests: XCTestCase {

    // MARK: Helpers

    private func echoTool() -> Tool {
        Tool(name: "echo",
             description: "Echoes the input",
             parameters: Schema.object(["text": Schema.string("Text to echo")], required: ["text"])) { args, _ in
            ToolResult("echo: \(args.string("text") ?? "")")
        }
    }

    private func collect(_ stream: AsyncStream<AgentEvent>) async -> [AgentEvent] {
        var events: [AgentEvent] = []
        for await e in stream { events.append(e) }
        return events
    }

    // MARK: JSONValue / ToolArgs

    func testJSONValueRoundTrip() throws {
        let value: JSONValue = ["name": "Twin Mill", "year": 2024, "loose": false, "tags": ["red", "th"]]
        let parsed = try JSONValue.parse(value.encodedString())
        XCTAssertEqual(parsed, value)
    }

    func testToolArgsAccessors() {
        let args = ToolArgs(jsonString: #"{"query":"kombi","year":2024,"loose":true}"#)
        XCTAssertEqual(args.string("query"), "kombi")
        XCTAssertEqual(args.int("year"), 2024)
        XCTAssertEqual(args.bool("loose"), true)
        XCTAssertNil(args.string("missing"))
    }

    func testToolArgsMalformedJSONIsEmptyNotCrash() {
        let args = ToolArgs(jsonString: "not json{{")
        XCTAssertNil(args.string("anything"))
    }

    // MARK: Registry

    func testRegistrySchemasAndDispatch() async {
        let registry = ToolRegistry()
        registry.register(echoTool())
        XCTAssertEqual(registry.toolNames, ["echo"])
        XCTAssertEqual(registry.schemas.count, 1)
        XCTAssertEqual(registry.schemas[0]["function"]?["name"]?.stringValue, "echo")

        let (message, result) = await registry.dispatch(
            ToolCall(id: "1", name: "echo", arguments: #"{"text":"hi"}"#),
            context: AgentContext())
        XCTAssertEqual(message.role, .tool)
        XCTAssertEqual(message.toolCallId, "1")
        XCTAssertEqual(result?.content, "echo: hi")
    }

    func testRegistryUnknownToolBecomesModelVisibleError() async {
        let registry = ToolRegistry()
        registry.register(echoTool())
        let (message, result) = await registry.dispatch(
            ToolCall(id: "9", name: "nope", arguments: "{}"), context: AgentContext())
        XCTAssertNil(result)
        XCTAssertTrue(message.content?.contains("unknown tool 'nope'") == true)
    }

    // MARK: Context

    func testContextDIAndState() throws {
        let ctx = AgentContext()
        ctx.register(String.self, "hello")
        XCTAssertEqual(ctx.resolve(String.self), "hello")
        XCTAssertEqual(try ctx.require(String.self), "hello")
        XCTAssertThrowsError(try ctx.require(Int.self))
        ctx.set("count", 3)
        XCTAssertEqual(ctx.get("count", as: Int.self), 3)
    }

    // MARK: Memory

    func testMemoryWindowNeverSplitsToolExchange() {
        let memory = AgentMemory(windowSize: 2)
        memory.append(.user("q1"))
        memory.append(.assistantToolCalls([ToolCall(id: "1", name: "echo", arguments: "{}")]))
        memory.append(.tool(callId: "1", content: "r1"))
        memory.append(.assistant("a1"))
        // Window of 2 would start at the tool message — must expand to the call.
        let window = memory.window
        XCTAssertEqual(window.first?.toolCalls?.first?.id, "1")
        XCTAssertEqual(window.count, 3)
        XCTAssertEqual(memory.transcript.count, 4)
    }

    func testMemoryStoreRoundTripAndClear() throws {
        let store = InMemoryStore()
        let m1 = AgentMemory(store: store)
        m1.append(.user("hello"))
        m1.append(.assistant("hi!"))
        // New memory over the same store restores the transcript.
        let m2 = AgentMemory(store: store)
        XCTAssertEqual(m2.transcript.count, 2)
        m2.clear()
        XCTAssertTrue(((try? store.load()) ?? []).isEmpty)
    }

    // MARK: Agent run

    func testAgentToolLoopEventOrderAndTranscript() async {
        let transport = ScriptedTransport(script: [
            .assistantToolCalls([ToolCall(id: "c1", name: "echo", arguments: #"{"text":"kombi"}"#)]),
            .assistant("You have 3 Kombis."),
        ])
        let registry = ToolRegistry()
        registry.register(echoTool())
        let agent = Agent(instructions: "You are a test agent.",
                          transport: transport, registry: registry)

        let events = await collect(agent.run("how many kombis?"))

        // runStarted, thinking, toolStarted, toolFinished, thinking, finalMessage
        guard events.count == 6 else { return XCTFail("unexpected events: \(events)") }
        if case .runStarted = events[0] {} else { XCTFail("0: \(events[0])") }
        if case .thinking = events[1] {} else { XCTFail("1: \(events[1])") }
        if case .toolStarted(let name, let args) = events[2] {
            XCTAssertEqual(name, "echo"); XCTAssertEqual(args.string("text"), "kombi")
        } else { XCTFail("2: \(events[2])") }
        if case .toolFinished(_, let result) = events[3] {
            XCTAssertEqual(result.content, "echo: kombi")
        } else { XCTFail("3: \(events[3])") }
        if case .finalMessage(let text) = events[5] {
            XCTAssertEqual(text, "You have 3 Kombis.")
        } else { XCTFail("5: \(events[5])") }

        // Transcript: user, assistant(toolCalls), tool, assistant(final)
        let roles = agent.memory.transcript.map(\.role)
        XCTAssertEqual(roles, [.user, .assistant, .tool, .assistant])

        // The second model turn must have seen the tool result.
        XCTAssertEqual(transport.receivedBatches.count, 2)
        XCTAssertTrue(transport.receivedBatches[1].contains { $0.role == .tool && $0.content == "echo: kombi" })
        // And every batch leads with the system instructions.
        XCTAssertEqual(transport.receivedBatches[0].first?.role, .system)
    }

    func testAgentMaxTurnsFails() async {
        // Script always returns tool calls — the agent must give up at maxTurns.
        let transport = ScriptedTransport(script: (0..<5).map { i in
            .assistantToolCalls([ToolCall(id: "c\(i)", name: "echo", arguments: #"{"text":"x"}"#)])
        })
        let registry = ToolRegistry()
        registry.register(echoTool())
        let agent = Agent(instructions: "t", transport: transport, registry: registry, maxTurns: 3)

        let events = await collect(agent.run("loop forever"))
        guard case .failed(let message)? = events.last else {
            return XCTFail("expected failure, got \(events)")
        }
        XCTAssertTrue(message.contains("3 turns"))
    }

    func testAgentTransportErrorSurfacesAsFailed() async {
        let transport = ScriptedTransport(script: []) // immediately throws emptyResponse
        let agent = Agent(instructions: "t", transport: transport, registry: ToolRegistry())
        let events = await collect(agent.run("hi"))
        guard case .failed? = events.last else {
            return XCTFail("expected failed, got \(events)")
        }
    }
}
