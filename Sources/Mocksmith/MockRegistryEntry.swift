import Synchronization

/// A channel stored by a mock registry, with its concrete type and type-erased operations.
struct MockRegistryEntry {
    let value: any AnyObject & Sendable
    let type: ObjectIdentifier
    let reset: @Sendable ([MockScope]) -> Void
    let invocations: @Sendable () -> [_MocksmithInvocation]
    let unverifiedInvocations: @Sendable () -> [_MocksmithInvocation]

    init<Arguments, Ephemeral, Output>(_ member: MockMember<Arguments, Ephemeral, Output>) {
        value = member
        type = ObjectIdentifier(MockMember<Arguments, Ephemeral, Output>.self)
        reset = member.reset
        invocations = { member.orderedInvocations }
        unverifiedInvocations = { member._mocksmithUnverifiedInvocations }
    }

    init<Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable>(
        _ member: TransientMockMember<Arguments, Ephemeral, Output>
    ) {
        value = member
        type = ObjectIdentifier(TransientMockMember<Arguments, Ephemeral, Output>.self)
        reset = member.reset
        invocations = { member.orderedInvocations }
        unverifiedInvocations = { member._mocksmithUnverifiedInvocations }
    }
}

/// Returns the channel stored under `lookup`, first storing `make()` as `entry` describes it if there is
/// none. `make` runs outside the lock; when another thread stored a channel meanwhile, that channel wins.
/// Stops with a precondition failure naming `registry` and `key` when the stored channel has another type.
///
/// Always inlined so each registry's dictionary is specialized for its concrete key type, and generic over
/// the member only as `AnyObject` so lookups need no conformance of the generic member type.
@inline(__always) func registeredMember<Key: Hashable & Sendable, Member: AnyObject & Sendable>(
    _ lookup: Key,
    in entries: borrowing Mutex<[Key: MockRegistryEntry]>,
    registry: StaticString,
    key: String,
    make: () -> Member,
    entry: (Member) -> MockRegistryEntry
) -> Member {
    let type = ObjectIdentifier(Member.self)
    if let (value, existingType) = entries.withLock({ $0[lookup].map { ($0.value, $0.type) } }) {
        guard existingType == type else {
            preconditionFailure("\(registry) mock member type changed for \(key)")
        }
        return unsafeDowncast(value, to: Member.self)
    }

    let candidate = make()
    return entries.withLock { entries in
        if let existing = entries[lookup] {
            guard existing.type == type else {
                preconditionFailure("\(registry) mock member type changed for \(key)")
            }
            return unsafeDowncast(existing.value, to: Member.self)
        }
        entries[lookup] = entry(candidate)
        return candidate
    }
}
