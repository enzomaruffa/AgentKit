//
//  Agent.swift
//  AgentKit
//
//  The runtime: prompt in → (model turn ⇄ tool execution)* → final answer,
//  emitted as an AsyncStream of events so hosts can render activity live.
//

import Foundation

public enum AgentEvent: Sendable {
    case runStarted
    /// A model turn is in flight.
    case thinking
    case toolStarted(name: String, args: ToolArgs)
    case toolFinished(name: String, result: ToolResult)
    case finalMessage(String)
    case failed(message: String)
}

public final class Agent: @unchecked Sendable {
    public let instructions: String
    public let transport: any LLMTransport
    public let registry: ToolRegistry
    public let memory: AgentMemory
    public let context: AgentContext
    public let maxTurns: Int

    public init(instructions: String,
                transport: any LLMTransport,
                registry: ToolRegistry,
                memory: AgentMemory = AgentMemory(),
                context: AgentContext = AgentContext(),
                maxTurns: Int = 8) {
        self.instructions = instructions
        self.transport = transport
        self.registry = registry
        self.memory = memory
        self.context = context
        self.maxTurns = maxTurns
    }

    /// Run one user prompt to completion, streaming events. The transcript
    /// (user, assistant, tool messages) is appended to `memory` as it goes.
    public func run(_ prompt: String) -> AsyncStream<AgentEvent> {
        AsyncStream { continuation in
            let task = Task {
                continuation.yield(.runStarted)
                memory.append(.user(prompt))

                do {
                    var turns = 0
                    while turns < maxTurns {
                        turns += 1
                        try Task.checkCancellation()

                        continuation.yield(.thinking)
                        let messages = [LLMMessage.system(instructions)] + memory.window
                        let reply = try await transport.complete(messages: messages,
                                                                 tools: registry.schemas)
                        memory.append(reply)

                        if let calls = reply.toolCalls, !calls.isEmpty {
                            for call in calls {
                                try Task.checkCancellation()
                                continuation.yield(.toolStarted(name: call.name,
                                                                args: ToolArgs(jsonString: call.arguments)))
                                let (toolMessage, result) = await registry.dispatch(call, context: context)
                                memory.append(toolMessage)
                                continuation.yield(.toolFinished(
                                    name: call.name,
                                    result: result ?? ToolResult(toolMessage.content ?? "")))
                            }
                            continue // next model turn sees the tool results
                        }

                        guard let text = reply.content, !text.isEmpty else {
                            throw AgentError.emptyResponse
                        }
                        continuation.yield(.finalMessage(text))
                        continuation.finish()
                        return
                    }
                    throw AgentError.maxTurnsExceeded(maxTurns)
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.yield(.failed(message: error.localizedDescription))
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
