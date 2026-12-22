import Synchronization

/// Stores mock runtime channels keyed by member and generic type specialization.
public final class GenericMockRegistry: Sendable {
    private struct Key: Hashable {
        let key: String
        let types: [ObjectIdentifier]
    }

    private let entries = Mutex<[Key: MockRegistryEntry]>([:])

    /// Creates an empty registry. A generated mock that needs one creates its own.
    public init() {}

    /// Returns the channel for `key` specialized by `types`, creating it with `make` on first use.
    ///
    /// The same `key` and `types` always return the same channel. `make` runs outside the registry lock,
    /// so racing threads can run it more than once; only one result is kept. Asking for an existing
    /// channel with different `Arguments`, `Ephemeral`, or `Output` types is a precondition failure.
    ///
    /// - Parameters:
    ///   - key: Identifies the requirement within the mock.
    ///   - types: The generic arguments of the call.
    ///   - make: Creates the channel.
    public func member<Arguments, Ephemeral, Output>(
        key: String,
        types: [Any.Type],
        make: () -> MockMember<Arguments, Ephemeral, Output>
    ) -> MockMember<Arguments, Ephemeral, Output> {
        member(key: key, typeIDs: types.map(ObjectIdentifier.init), make: make)
    }

    /// Like the `types:` overload, with the specialization already converted to identifiers.
    /// Generated code uses this for parameter packs.
    public func member<Arguments, Ephemeral, Output>(
        key: String,
        typeIDs: [ObjectIdentifier],
        make: () -> MockMember<Arguments, Ephemeral, Output>
    ) -> MockMember<Arguments, Ephemeral, Output> {
        registeredMember(Key(key: key, types: typeIDs), in: entries, registry: "Generic", key: key, make: make, entry: MockRegistryEntry.init)
    }

    /// Returns the count-only channel for a noncopyable requirement, keyed by `key` and `types`,
    /// creating it with `make` on first use.
    ///
    /// `make` can run more than once when threads race, and only one result is kept. Asking for an
    /// existing channel of another type is a precondition failure.
    public func member<Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable>(
        key: String,
        types: [Any.Type],
        make: () -> TransientMockMember<Arguments, Ephemeral, Output>
    ) -> TransientMockMember<Arguments, Ephemeral, Output> {
        member(key: key, typeIDs: types.map(ObjectIdentifier.init), make: make)
    }

    /// Like the `types:` overload for noncopyable requirements, with the specialization already
    /// converted to identifiers.
    public func member<Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable>(
        key: String,
        typeIDs: [ObjectIdentifier],
        make: () -> TransientMockMember<Arguments, Ephemeral, Output>
    ) -> TransientMockMember<Arguments, Ephemeral, Output> {
        registeredMember(Key(key: key, types: typeIDs), in: entries, registry: "Generic", key: key, make: make, entry: MockRegistryEntry.init)
    }

    /// Resets every channel in the registry. `scopes` selects what is cleared. The default is
    /// everything; an empty array clears nothing.
    public func reset(_ scopes: [MockScope] = Array(MockScope.all)) {
        let resets = entries.withLock { $0.values.map(\.reset) }
        resets.forEach { $0(scopes) }
    }

    /// The recorded calls of every channel. Calls from one channel are in call order, but the channels
    /// are concatenated in no particular order. Sort by `sequence` to get the overall order.
    public var orderedInvocations: [_MocksmithInvocation] {
        let snapshots = entries.withLock { $0.values.map(\.invocations) }
        return snapshots.flatMap { $0() }
    }

    /// The recorded calls that no successful verification has covered, grouped by channel in no
    /// particular order.
    public var unverifiedInvocations: [_MocksmithInvocation] {
        let snapshots = entries.withLock { $0.values.map(\.unverifiedInvocations) }
        return snapshots.flatMap { $0() }
    }
}
