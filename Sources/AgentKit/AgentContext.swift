//
//  AgentContext.swift
//  AgentKit
//
//  Dependency injection + session state handed to every tool execution.
//  Register app services by type; tools resolve what they need. The state
//  bag lets tools share values within a session.
//

import Foundation

public final class AgentContext: @unchecked Sendable {
    private let lock = NSLock()
    private var services: [ObjectIdentifier: Any] = [:]
    private var state: [String: any Sendable] = [:]

    public init() {}

    // MARK: Services (typed DI)

    public func register<T>(_ type: T.Type, _ instance: T) {
        lock.lock(); defer { lock.unlock() }
        services[ObjectIdentifier(type)] = instance
    }

    public func resolve<T>(_ type: T.Type) -> T? {
        lock.lock(); defer { lock.unlock() }
        return services[ObjectIdentifier(type)] as? T
    }

    /// Resolve or crash with a clear message — for dependencies a tool
    /// cannot function without.
    public func require<T>(_ type: T.Type) throws -> T {
        guard let value = resolve(type) else {
            throw AgentError.missingDependency(String(describing: type))
        }
        return value
    }

    // MARK: Session state

    public func set(_ key: String, _ value: any Sendable) {
        lock.lock(); defer { lock.unlock() }
        state[key] = value
    }

    public func get<T>(_ key: String, as type: T.Type = T.self) -> T? {
        lock.lock(); defer { lock.unlock() }
        return state[key] as? T
    }
}

public enum AgentError: Error, LocalizedError, Equatable {
    case missingDependency(String)
    case maxTurnsExceeded(Int)
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case .missingDependency(let name): return "Missing dependency: \(name)"
        case .maxTurnsExceeded(let n): return "Agent exceeded \(n) turns without a final answer."
        case .emptyResponse: return "The model returned an empty response."
        }
    }
}
