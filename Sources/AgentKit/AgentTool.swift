//
//  AgentTool.swift
//  AgentKit
//
//  Tools the model can call. Conform a type to `AgentTool` (or use the
//  `Tool` closure builder), group tools in a `Toolkit`, register with a
//  `ToolRegistry`.
//

import Foundation

// MARK: - Arguments

/// Decoded tool-call arguments with typed accessors.
public struct ToolArgs: Sendable, Equatable {
    public let raw: JSONValue

    public init(raw: JSONValue) { self.raw = raw }

    public init(jsonString: String) {
        self.raw = (try? JSONValue.parse(jsonString)) ?? .object([:])
    }

    public func string(_ key: String) -> String? {
        guard let v = raw[key]?.stringValue, !v.isEmpty else { return nil }
        return v
    }
    public func int(_ key: String) -> Int? { raw[key]?.intValue }
    public func double(_ key: String) -> Double? { raw[key]?.doubleValue }
    public func bool(_ key: String) -> Bool? { raw[key]?.boolValue }
}

// MARK: - Result

/// What a tool returns: `content` goes back to the model; `payload` is an
/// optional typed value the host UI can render (cards, links, …).
public struct ToolResult: Sendable {
    public var content: String
    public var payload: (any Sendable)?

    public init(_ content: String, payload: (any Sendable)? = nil) {
        self.content = content
        self.payload = payload
    }
}

// MARK: - Tool protocol

public protocol AgentTool: Sendable {
    var name: String { get }
    var description: String { get }
    /// JSON-schema for the arguments (use the `Schema` helpers).
    var parameters: JSONValue { get }
    func execute(args: ToolArgs, context: AgentContext) async throws -> ToolResult
}

/// Closure-based tool for ergonomic registration.
public struct Tool: AgentTool {
    public let name: String
    public let description: String
    public let parameters: JSONValue
    private let handler: @Sendable (ToolArgs, AgentContext) async throws -> ToolResult

    public init(name: String, description: String, parameters: JSONValue,
                execute: @escaping @Sendable (ToolArgs, AgentContext) async throws -> ToolResult) {
        self.name = name
        self.description = description
        self.parameters = parameters
        self.handler = execute
    }

    public func execute(args: ToolArgs, context: AgentContext) async throws -> ToolResult {
        try await handler(args, context)
    }
}

// MARK: - Toolkit

/// A named group of related tools (Agno-style).
public protocol Toolkit: Sendable {
    var tools: [any AgentTool] { get }
}
