import MocksmithTesting
import Testing

@Test func `ing adapter reexports core mock APIs`() {
    let count: Count = .exactly(1)
    #expect(count.matches(1))
}
