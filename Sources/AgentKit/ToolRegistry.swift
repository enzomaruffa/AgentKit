//
//  ToolRegistry.swift
//  AgentKit
//
//  Owns the tool set: produces OpenAI-style tool schemas for the transport
//  and dispatches tool calls. Errors (unknown tool, tool throwing) are
//  converted into model-visible tool messages — a run never crashes on a
//  bad call.
//

import Foundation

public final class ToolRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var tools: [String: any AgentTool] = [:]

    public init() {}

    public convenience init(toolkits: [any Toolkit]) {
        self.init()
        toolkits.forEach { register($0) }
    }

    // MARK: Registration

    public func register(_ tool: any AgentTool) {
        lock.lock(); defer { lock.unlock() }
        tools[tool.name] = tool
    }

    public func register(_ toolkit: any Toolkit) {
        toolkit.tools.forEach { register($0) }
    }

    public var toolNames: [String] {
        lock.lock(); defer { lock.unlock() }
        return Array(tools.keys).sorted()
    }

    // MARK: Schemas (OpenAI chat-completions `tools` format)

    public var schemas: [JSONValue] {
        lock.lock(); defer { lock.unlock() }
        return tools.values.sorted { $0.name < $1.name }.map { tool in
            .object([
                "type": "function",
                "function": .object([
                    "name": .string(tool.name),
                    "description": .string(tool.description),
                    "parameters": tool.parameters,
                ]),
            ])
        }
    }

    // MARK: Dispatch

    /// Execute a tool call; always returns a `role: tool` message for the
    /// transcript plus the raw result (nil when the call failed).
    public func dispatch(_ call: ToolCall, context: AgentContext) async -> (message: LLMMessage, result: ToolResult?) {
        let tool: (any AgentTool)? = {
            lock.lock(); defer { lock.unlock() }
            return tools[call.name]
        }()
        guard let tool else {
            return (.tool(callId: call.id, content: "Error: unknown tool '\(call.name)'. Available: \(toolNames.joined(separator: ", "))"), nil)
        }
        do {
            let result = try await tool.execute(args: ToolArgs(jsonString: call.arguments), context: context)
            return (.tool(callId: call.id, content: result.content), result)
        } catch {
            return (.tool(callId: call.id, content: "Error executing \(call.name): \(error.localizedDescription)"), nil)
        }
    }
}
