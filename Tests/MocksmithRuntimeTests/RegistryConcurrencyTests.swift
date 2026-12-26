import Dispatch
import Mocksmith
import Synchronization
import Testing

/// Collects the identities of members returned from concurrent registry lookups.
private final class Identities: Sendable {
    private let values = Mutex<[ObjectIdentifier]>([])

    var unique: Set<ObjectIdentifier> {
        values.withLock { Set($0) }
    }

    var count: Int {
        values.withLock { $0.count }
    }

    func append(_ object: AnyObject) {
        values.withLock { $0.append(ObjectIdentifier(object)) }
    }
}

private enum Owner {}

private let threads = 32

@Test func `generic registry concurrent first access shares one member`() {
    let registry = GenericMockRegistry()
    let members = Identities()
    let transients = Identities()
    let types = [ObjectIdentifier(Int.self)]
    DispatchQueue.concurrentPerform(iterations: threads) { _ in
        members.append(registry.member(key: "value", typeIDs: types) { MockMember<Int, Void, Int>(name: "value") })
        transients.append(registry.member(key: "transient", typeIDs: types) { TransientMockMember<Int, Void, Int>(name: "transient") })
    }

    #expect(members.count == threads && members.unique.count == 1)
    #expect(transients.count == threads && transients.unique.count == 1)
}

@Test func `static registry concurrent first access shares one member`() {
    let registry = StaticMockRegistry()
    let members = Identities()
    let transients = Identities()
    DispatchQueue.concurrentPerform(iterations: threads) { _ in
        members.append(registry.member(owner: Owner.self, key: "value") { MockMember<Int, Void, Int>(name: "value") })
        transients.append(registry.member(owner: Owner.self, key: "transient") { TransientMockMember<Int, Void, Int>(name: "transient") })
    }

    #expect(members.count == threads && members.unique.count == 1)
    #expect(transients.count == threads && transients.unique.count == 1)
}

@Test func `registries keep concurrent specializations separate`() {
    let generic = GenericMockRegistry()
    let staticRegistry = StaticMockRegistry()
    let strings = Identities()
    let integers = Identities()
    DispatchQueue.concurrentPerform(iterations: threads) { index in
        if index.isMultiple(of: 2) {
            strings.append(generic.member(key: "echo", typeIDs: [ObjectIdentifier(String.self)]) { MockMember<String, Void, String>(name: "echo") })
            strings.append(staticRegistry.member(owner: Owner.self, key: "echo", typeIDs: [ObjectIdentifier(String.self)]) {
                MockMember<String, Void, String>(name: "echo")
            })
        } else {
            integers.append(generic.member(key: "echo", typeIDs: [ObjectIdentifier(Int.self)]) { MockMember<Int, Void, Int>(name: "echo") })
            integers.append(staticRegistry.member(owner: Owner.self, key: "echo", typeIDs: [ObjectIdentifier(Int.self)]) {
                MockMember<Int, Void, Int>(name: "echo")
            })
        }
    }

    // One member per registry and specialization.
    #expect(strings.unique.count == 2)
    #expect(integers.unique.count == 2)
    #expect(strings.unique.isDisjoint(with: integers.unique))
}
