//
//  Messages.swift
//  AgentKit
//
//  Wire types for the conversation transcript — OpenAI-compatible shapes so
//  any chat-completions-style backend can serve as the transport.
//

import Foundation

public struct ToolCall: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// Raw JSON string of the arguments (OpenAI convention).
    public var arguments: String

    public init(id: String, name: String, arguments: String) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }
}

public struct LLMMessage: Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable {
        case system, user, assistant, tool
    }

    public var role: Role
    public var content: String?
    public var toolCalls: [ToolCall]?
    /// For `role == .tool`: the id of the tool call this message answers.
    public var toolCallId: String?

    public init(role: Role, content: String? = nil,
                toolCalls: [ToolCall]? = nil, toolCallId: String? = nil) {
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolCallId = toolCallId
    }

    public static func system(_ text: String) -> LLMMessage { .init(role: .system, content: text) }
    public static func user(_ text: String) -> LLMMessage { .init(role: .user, content: text) }
    public static func assistant(_ text: String) -> LLMMessage { .init(role: .assistant, content: text) }
    public static func assistantToolCalls(_ calls: [ToolCall]) -> LLMMessage {
        .init(role: .assistant, toolCalls: calls)
    }
    public static func tool(callId: String, content: String) -> LLMMessage {
        .init(role: .tool, content: content, toolCallId: callId)
    }
}
