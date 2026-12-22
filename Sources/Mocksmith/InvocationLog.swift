/// The recorded invocation sequences of one mock member and which of them a verification covered.
///
/// Not thread-safe; members keep it in their locked state. Appending a sequence assigned under that lock
/// keeps `sequences` ascending.
struct InvocationLog {
    var sequences: [UInt64] = []
    private var verified: Set<UInt64> = []

    func invocations(of member: String) -> [_MocksmithInvocation] {
        sequences.map { .init(sequence: $0, member: member) }
    }

    func unverifiedInvocations(of member: String) -> [_MocksmithInvocation] {
        sequences.compactMap { verified.contains($0) ? nil : .init(sequence: $0, member: member) }
    }

    /// Marks `candidates` verified, skipping any removed by a reset since they were read.
    mutating func markVerified(_ candidates: [UInt64]) {
        verified.formUnion(candidates.filter { sequences.sortedIndex(of: $0) != nil })
    }

    mutating func removeAll() {
        sequences.removeAll()
        verified.removeAll()
    }
}
