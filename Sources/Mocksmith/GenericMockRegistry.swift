import Synchronization

/// Stores mock runtime channels keyed by member and generic type specialization.
public final class GenericMockRegistry: Sendable {
    private struct Key: Hashable {
        let key: String
        let types: [ObjectIdentifier]
    }

    private let entries = Mutex<[Key: MockRegistryEntry]>([:])

    public init() {}

    public func member<Arguments, Ephemeral, Output>(
        key: String,
        types: [Any.Type],
        make: () -> MockMember<Arguments, Ephemeral, Output>
    ) -> MockMember<Arguments, Ephemeral, Output> {
        member(key: key, typeIDs: types.map(ObjectIdentifier.init), make: make)
    }

    public func member<Arguments, Ephemeral, Output>(
        key: String,
        typeIDs: [ObjectIdentifier],
        make: () -> MockMember<Arguments, Ephemeral, Output>
    ) -> MockMember<Arguments, Ephemeral, Output> {
        registeredMember(Key(key: key, types: typeIDs), in: entries, registry: "Generic", key: key, make: make, entry: MockRegistryEntry.init)
    }

    public func member<Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable>(
        key: String,
        types: [Any.Type],
        make: () -> TransientMockMember<Arguments, Ephemeral, Output>
    ) -> TransientMockMember<Arguments, Ephemeral, Output> {
        member(key: key, typeIDs: types.map(ObjectIdentifier.init), make: make)
    }

    public func member<Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable>(
        key: String,
        typeIDs: [ObjectIdentifier],
        make: () -> TransientMockMember<Arguments, Ephemeral, Output>
    ) -> TransientMockMember<Arguments, Ephemeral, Output> {
        registeredMember(Key(key: key, types: typeIDs), in: entries, registry: "Generic", key: key, make: make, entry: MockRegistryEntry.init)
    }

    public func reset(_ scopes: [MockScope] = Array(MockScope.all)) {
        let resets = entries.withLock { $0.values.map(\.reset) }
        resets.forEach { $0(scopes) }
    }

    public var orderedInvocations: [_MocksmithInvocation] {
        let snapshots = entries.withLock { $0.values.map(\.invocations) }
        return snapshots.flatMap { $0() }
    }

    public var unverifiedInvocations: [_MocksmithInvocation] {
        let snapshots = entries.withLock { $0.values.map(\.unverifiedInvocations) }
        return snapshots.flatMap { $0() }
    }
}
