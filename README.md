# AgentKit

A tiny, dependency-free Swift agent runtime — Agno-inspired, built on native
LLM tool calling. Bring your own model endpoint; AgentKit gives you the loop,
the tools, the memory, and a live event stream for your UI.

- **Tools & toolkits** — conform to `AgentTool` (or use the `Tool` closure
  builder), group them in `Toolkit`s, register in a `ToolRegistry`. Schemas
  are emitted in OpenAI `tools` format; bad calls become model-visible
  errors, never crashes.
- **Context** — typed dependency injection (`register`/`resolve`/`require`)
  plus a session state bag, handed to every tool execution.
- **Memory** — full transcript with a model window that never splits a tool
  exchange, behind a pluggable `MemoryStore` (in-memory default; persist it
  however you like — SQLite, files, CloudKit).
- **Events** — `agent.run(prompt)` returns an `AsyncStream<AgentEvent>`:
  `runStarted → thinking → toolStarted/toolFinished… → finalMessage`, so
  chat UIs can render activity live.
- **Transport seam** — `LLMTransport` is one async function. Point it at an
  OpenAI-compatible endpoint, your own server proxy, an on-device model, or
  the bundled `ScriptedTransport` for deterministic tests.

Zero dependencies. iOS 17+ / macOS 14+.

## Usage

```swift
import AgentKit

// 1. A tool
let weather = Tool(
    name: "get_weather",
    description: "Current weather for a city",
    parameters: Schema.object(["city": Schema.string("City name")], required: ["city"])
) { args, context in
    let service = try context.require(WeatherService.self)
    let report = try await service.current(city: args.string("city") ?? "")
    return ToolResult(report.summary, payload: report)   // payload goes to your UI
}

// 2. A transport (here: your server proxy keeping the API key server-side)
struct ProxyTransport: LLMTransport {
    func complete(messages: [LLMMessage], tools: [JSONValue]) async throws -> LLMMessage {
        // POST { messages, tools } to your endpoint, decode the assistant message
    }
}

// 3. The agent
let registry = ToolRegistry()
registry.register(weather)

let context = AgentContext()
context.register(WeatherService.self, WeatherService())

let agent = Agent(instructions: "You are a helpful assistant.",
                  transport: ProxyTransport(),
                  registry: registry,
                  context: context)

for await event in agent.run("What's the weather in Curitiba?") {
    switch event {
    case .toolStarted(let name, _): print("⚙️ \(name)…")
    case .finalMessage(let text):   print(text)
    default: break
    }
}
```

### Testing your agent

```swift
let transport = ScriptedTransport(script: [
    .assistantToolCalls([ToolCall(id: "1", name: "get_weather", arguments: #"{"city":"Curitiba"}"#)]),
    .assistant("22°C and sunny."),
])
```

## License

MIT
