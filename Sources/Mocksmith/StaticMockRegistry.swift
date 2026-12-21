import Synchronization

/// Stores static mock runtime channels keyed by owner, member, and type specialization.
public final class StaticMockRegistry: Sendable {
    private struct Key: Hashable {
        let owner: ObjectIdentifier
        let key: String
        let types: [ObjectIdentifier]
    }

    /// The registry generated static mocks use: the one ``withIsolatedStaticMocks(isolation:_:)`` installed
    /// for the current task, or else the process-wide default registry.
    public static var shared: StaticMockRegistry {
        isolated ?? global
    }

    @TaskLocal static var isolated: StaticMockRegistry?
    private static let global = StaticMockRegistry()

    private let entries = Mutex<[Key: MockRegistryEntry]>([:])

    public init() {}

    public func member<Arguments, Ephemeral, Output>(
        owner: Any.Type,
        key: String,
        types: [Any.Type] = [],
        make: () -> MockMember<Arguments, Ephemeral, Output>
    ) -> MockMember<Arguments, Ephemeral, Output> {
        member(owner: owner, key: key, typeIDs: types.map(ObjectIdentifier.init), make: make)
    }

    public func member<Arguments, Ephemeral, Output>(
        owner: Any.Type,
        key: String,
        typeIDs: [ObjectIdentifier],
        make: () -> MockMember<Arguments, Ephemeral, Output>
    ) -> MockMember<Arguments, Ephemeral, Output> {
        registeredMember(Key(owner: ObjectIdentifier(owner), key: key, types: typeIDs), in: entries, registry: "Static", key: key, make: make, entry: MockRegistryEntry.init)
    }

    public func member<Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable>(
        owner: Any.Type,
        key: String,
        types: [Any.Type] = [],
        make: () -> TransientMockMember<Arguments, Ephemeral, Output>
    ) -> TransientMockMember<Arguments, Ephemeral, Output> {
        member(owner: owner, key: key, typeIDs: types.map(ObjectIdentifier.init), make: make)
    }

    public func member<Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable>(
        owner: Any.Type,
        key: String,
        typeIDs: [ObjectIdentifier],
        make: () -> TransientMockMember<Arguments, Ephemeral, Output>
    ) -> TransientMockMember<Arguments, Ephemeral, Output> {
        registeredMember(Key(owner: ObjectIdentifier(owner), key: key, types: typeIDs), in: entries, registry: "Static", key: key, make: make, entry: MockRegistryEntry.init)
    }

    public func reset(owner: Any.Type, scopes: [MockScope] = Array(MockScope.all)) {
        let identifier = ObjectIdentifier(owner)
        let resets = entries.withLock {
            $0.compactMap { $0.key.owner == identifier ? $0.value.reset : nil }
        }
        resets.forEach { $0(scopes) }
    }

    public func orderedInvocations(owner: Any.Type) -> [_MocksmithInvocation] {
        let identifier = ObjectIdentifier(owner)
        let snapshots = entries.withLock {
            $0.compactMap { $0.key.owner == identifier ? $0.value.invocations : nil }
        }
        return snapshots.flatMap { $0() }
    }

    public func unverifiedInvocations(owner: Any.Type) -> [_MocksmithInvocation] {
        let identifier = ObjectIdentifier(owner)
        let snapshots = entries.withLock {
            $0.compactMap { $0.key.owner == identifier ? $0.value.unverifiedInvocations : nil }
        }
        return snapshots.flatMap { $0() }
    }

    func remove(owner: Any.Type, key: String) {
        let identifier = ObjectIdentifier(owner)
        let retired = entries.withLock { entries in
            let keys = entries.keys.filter { $0.owner == identifier && $0.key == key }
            return keys.compactMap { entries.removeValue(forKey: $0) }
        }
        withExtendedLifetime(retired) {}
    }
}
