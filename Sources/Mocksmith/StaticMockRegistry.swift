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

    /// Creates an empty registry, separate from ``shared``. Generated static mocks only use ``shared``.
    public init() {}

    /// Returns the channel of the mock type `owner` for `key` specialized by `types`, creating it with
    /// `make` on first use.
    ///
    /// `make` runs outside the registry lock, so racing threads can run it more than once; only one result
    /// is kept. Asking for an existing channel with different `Arguments`, `Ephemeral`, or `Output` types
    /// is a precondition failure.
    ///
    /// - Parameters:
    ///   - owner: The mock type that declares the static member.
    ///   - key: Identifies the requirement within `owner`.
    ///   - types: The generic arguments of the call.
    ///   - make: Creates the channel.
    public func member<Arguments, Ephemeral, Output>(
        owner: Any.Type,
        key: String,
        types: [Any.Type] = [],
        make: () -> MockMember<Arguments, Ephemeral, Output>
    ) -> MockMember<Arguments, Ephemeral, Output> {
        member(owner: owner, key: key, typeIDs: types.map(ObjectIdentifier.init), make: make)
    }

    /// Like the `types:` overload, with the specialization already converted to identifiers.
    /// Generated code uses this for parameter packs.
    public func member<Arguments, Ephemeral, Output>(
        owner: Any.Type,
        key: String,
        typeIDs: [ObjectIdentifier],
        make: () -> MockMember<Arguments, Ephemeral, Output>
    ) -> MockMember<Arguments, Ephemeral, Output> {
        registeredMember(Key(owner: ObjectIdentifier(owner), key: key, types: typeIDs), in: entries, registry: "Static", key: key, make: make, entry: MockRegistryEntry.init)
    }

    /// Returns the count-only channel for a noncopyable static requirement of `owner`, creating it with
    /// `make` on first use. Asking for an existing channel of another type is a precondition failure.
    public func member<Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable>(
        owner: Any.Type,
        key: String,
        types: [Any.Type] = [],
        make: () -> TransientMockMember<Arguments, Ephemeral, Output>
    ) -> TransientMockMember<Arguments, Ephemeral, Output> {
        member(owner: owner, key: key, typeIDs: types.map(ObjectIdentifier.init), make: make)
    }

    /// Like the `types:` overload for noncopyable requirements, with the specialization already
    /// converted to identifiers.
    public func member<Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable>(
        owner: Any.Type,
        key: String,
        typeIDs: [ObjectIdentifier],
        make: () -> TransientMockMember<Arguments, Ephemeral, Output>
    ) -> TransientMockMember<Arguments, Ephemeral, Output> {
        registeredMember(Key(owner: ObjectIdentifier(owner), key: key, types: typeIDs), in: entries, registry: "Static", key: key, make: make, entry: MockRegistryEntry.init)
    }

    /// Resets every channel of the mock type `owner`. The default clears everything; an empty array
    /// clears nothing.
    public func reset(owner: Any.Type, scopes: [MockScope] = Array(MockScope.all)) {
        let identifier = ObjectIdentifier(owner)
        let resets = entries.withLock {
            $0.compactMap { $0.key.owner == identifier ? $0.value.reset : nil }
        }
        resets.forEach { $0(scopes) }
    }

    /// The recorded calls of every channel of `owner`. Calls from one channel are in call order, but the
    /// channels are concatenated in no particular order. Sort by `sequence` to get the overall order.
    public func orderedInvocations(owner: Any.Type) -> [_MocksmithInvocation] {
        let identifier = ObjectIdentifier(owner)
        let snapshots = entries.withLock {
            $0.compactMap { $0.key.owner == identifier ? $0.value.invocations : nil }
        }
        return snapshots.flatMap { $0() }
    }

    /// The recorded calls of `owner` that no successful verification has covered, grouped by channel in
    /// no particular order.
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
