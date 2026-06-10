//
//  LLMTransport.swift
//  AgentKit
//
//  The seam between the agent runtime and whatever serves the model: an
//  API proxy, a direct OpenAI-compatible endpoint, an on-device model, or a
//  scripted fake for tests.
//

import Foundation

public protocol LLMTransport: Sendable {
    /// One model turn: full message window + tool schemas in, one assistant
    /// message out (text and/or tool calls).
    func complete(messages: [LLMMessage], tools: [JSONValue]) async throws -> LLMMessage
}

/// Deterministic transport for unit/UI tests: returns the scripted messages
/// in order, recording what it was asked.
public final class ScriptedTransport: LLMTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var script: [LLMMessage]
    public private(set) var receivedBatches: [[LLMMessage]] = []

    public init(script: [LLMMessage]) {
        self.script = script
    }

    public func complete(messages: [LLMMessage], tools: [JSONValue]) async throws -> LLMMessage {
        lock.lock(); defer { lock.unlock() }
        receivedBatches.append(messages)
        guard !script.isEmpty else { throw AgentError.emptyResponse }
        return script.removeFirst()
    }
}
