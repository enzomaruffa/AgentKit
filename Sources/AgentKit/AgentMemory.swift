//
//  AgentMemory.swift
//  AgentKit
//
//  Conversation history with windowing and a pluggable persistence store.
//  System instructions are NOT stored — the Agent prepends them per call —
//  so persisted history stays portable across instruction changes.
//

import Foundation

// MARK: - Store protocol

public protocol MemoryStore: Sendable {
    func load() throws -> [LLMMessage]
    func append(_ message: LLMMessage) throws
    func clear() throws
}

/// Default volatile store.
public final class InMemoryStore: MemoryStore, @unchecked Sendable {
    private let lock = NSLock()
    private var messages: [LLMMessage] = []

    public init() {}

    public func load() throws -> [LLMMessage] {
        lock.lock(); defer { lock.unlock() }
        return messages
    }

    public func append(_ message: LLMMessage) throws {
        lock.lock(); defer { lock.unlock() }
        messages.append(message)
    }

    public func clear() throws {
        lock.lock(); defer { lock.unlock() }
        messages.removeAll()
    }
}

// MARK: - Memory

public final class AgentMemory: @unchecked Sendable {
    private let lock = NSLock()
    private let store: MemoryStore
    /// Max messages handed to the model (most recent kept). The full history
    /// stays in the store; windowing only affects what the model sees.
    public let windowSize: Int

    private var cache: [LLMMessage]

    public init(store: MemoryStore = InMemoryStore(), windowSize: Int = 40) {
        self.store = store
        self.windowSize = windowSize
        self.cache = (try? store.load()) ?? []
    }

    /// Full persisted transcript (for rendering chat history).
    public var transcript: [LLMMessage] {
        lock.lock(); defer { lock.unlock() }
        return cache
    }

    /// The window sent to the model. Never splits a tool exchange: if the
    /// cut lands between an assistant tool-call and its tool results, the
    /// window expands to include the whole exchange.
    public var window: [LLMMessage] {
        lock.lock(); defer { lock.unlock() }
        guard cache.count > windowSize else { return cache }
        var start = cache.count - windowSize
        // Don't start on a tool message (its parent call would be missing).
        while start > 0, cache[start].role == .tool { start -= 1 }
        // ...and don't start right after a dangling assistant tool-call.
        if start > 0, cache[start - 1].toolCalls != nil { start -= 1 }
        return Array(cache[start...])
    }

    public func append(_ message: LLMMessage) {
        lock.lock(); defer { lock.unlock() }
        cache.append(message)
        try? store.append(message)
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        cache.removeAll()
        try? store.clear()
    }
}
