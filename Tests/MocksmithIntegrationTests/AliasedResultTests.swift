import Mocksmith
import MocksmithTesting
import Testing

private typealias Nothing = Void
private typealias MaybeInt = Int?
private typealias NestedInt = MaybeInt?
private typealias MaybeToken = AliasedToken?

private struct AliasedToken: ~Copyable {
    let raw: Int
}

@Mockable(.macro) private protocol AliasedResultService {
    var nothing: Nothing { get }
    var maybe: MaybeInt { get }
    subscript(_ index: Int) -> MaybeInt { get }
    subscript(nothing index: Int) -> Nothing { get }
    func run() -> Nothing
    func find(_ id: Int) -> MaybeInt
    func nested() -> NestedInt
    func anything() throws -> Any
    func visit(body: (Int) -> Void) -> Nothing
    func runAsync() async -> Nothing
    func findAsync(_ id: Int) async -> MaybeInt
    func runThrowing() throws -> Nothing
    func findThrowing() throws -> MaybeInt
    @MockNoncopyable func consume(_ token: consuming AliasedToken) -> Nothing
    @MockNoncopyable func exchange(_ token: consuming AliasedToken) -> MaybeToken
}

@Mockable(.macro) private protocol AssociatedResultService {
    associatedtype Item
    var item: Item { get }
    subscript(_ index: Int) -> Item { get }
    func load() -> Item
    func loadAsync() async -> Item
    @MockNoncopyable func redeem(_ token: consuming AliasedToken) -> Item
}

@Mockable(.macro) private protocol VoidMemberService {
    var done: Void { get }
    var doneThrowing: Void { get throws }
    var doneAsync: Void { get async }
    subscript(_ index: Int) -> Void { get }
    static var sharedDone: Void { get }
    @MockNoncopyable var transientDone: Void { get }
}

@Test(arguments: [MockDefaultPolicy.void, .voidAndOptional])
private func `relaxed defaults satisfy aliased void results`(policy: MockDefaultPolicy) async {
    let mock = AliasedResultServiceMock(defaults: policy)

    mock.nothing
    mock[nothing: 1]
    mock.run()
    mock.visit { _ in }
    await mock.runAsync()
    mock.consume(AliasedToken(raw: 1))

    Verify(mock, 1).nothing()
    Verify(mock, 1).subscriptGet(nothing: .value(1))
    Verify(mock, 1).run()
    Verify(mock, 1).visit()
    Verify(mock, 1).runAsync()
    Verify(mock, 1).consume()
}

@Test private func `optional defaults satisfy aliased optional results`() async {
    let mock = AliasedResultServiceMock(defaults: .voidAndOptional)

    #expect(mock.maybe == nil)
    #expect(mock[1] == nil)
    #expect(mock.find(1) == nil)
    #expect(await mock.findAsync(1) == nil)
    // The outer optional is empty, rather than holding an empty inner one.
    let isOuterNil = if case .none = mock.nested() {
        true
    } else {
        false
    }
    #expect(isOuterNil)
    let token = mock.exchange(AliasedToken(raw: 1))
    let isNil = token == nil
    #expect(isNil)
}

@Test private func `defaults satisfy associated types bound to void and optionals`() async {
    let void = AssociatedResultServiceMock<Void>(defaults: .void)
    void.item
    void[1]
    void.load()
    await void.loadAsync()
    void.redeem(AliasedToken(raw: 1))
    Verify(void, 1).load()

    let optional = AssociatedResultServiceMock<Int?>(defaults: .voidAndOptional)
    #expect(optional.item == nil)
    #expect(optional[1] == nil)
    #expect(optional.load() == nil)
    #expect(await optional.loadAsync() == nil)
    #expect(optional.redeem(AliasedToken(raw: 1)) == nil)
}

@Test private func `throwing aliased members stay strict and stubs win over defaults`() async {
    let mock = AliasedResultServiceMock(defaults: .voidAndOptional)
    #expect(throws: MockError.unstubbed("runThrowing")) { try mock.runThrowing() }
    #expect(throws: MockError.unstubbed("findThrowing")) { try mock.findThrowing() }

    Given(mock).maybe.willReturn(1)
    Given(mock).subscriptGet(.any).willReturn(2)
    Given(mock).find(.value(3)).willReturn(3)
    Given(mock).findAsync(.any).willReturn(4)
    #expect(mock.maybe == 1)
    #expect(mock[0] == 2)
    #expect(mock.find(3) == 3)
    #expect(mock.find(4) == nil)
    #expect(await mock.findAsync(1) == 4)
}

@Test private func `perform alone satisfies aliased void members`() async throws {
    let mock = AliasedResultServiceMock()
    var acted: [String] = []
    Perform(mock).nothing { acted.append("nothing") }
    Perform(mock).subscriptGet(nothing: .any) { _ in acted.append("subscript") }
    Perform(mock).run { acted.append("run") }
    Perform(mock).visit { body in body(1); acted.append("visit") }
    Perform(mock).runAsync { acted.append("runAsync") }
    Perform(mock).runThrowing { acted.append("runThrowing") }
    Perform(mock).consume(.any) { _ in acted.append("consume") }

    mock.nothing
    mock[nothing: 1]
    mock.run()
    mock.visit { #expect($0 == 1) }
    await mock.runAsync()
    try mock.runThrowing()
    mock.consume(AliasedToken(raw: 1))

    #expect(acted == ["nothing", "subscript", "run", "visit", "runAsync", "runThrowing", "consume"])
}

@Test(.isolatedStaticMocks) private func `perform alone satisfies void getters and subscripts`() async throws {
    let mock = VoidMemberServiceMock()
    var acted: [String] = []
    Perform(mock).done { acted.append("done") }
    Perform(mock).doneThrowing { acted.append("doneThrowing") }
    Perform(mock).doneAsync { acted.append("doneAsync") }
    Perform(mock).subscriptGet(.any) { _ in acted.append("subscript") }
    Perform(VoidMemberServiceMock.self).sharedDone { acted.append("sharedDone") }
    Perform(mock).transientDone { acted.append("transientDone") }

    mock.done
    try mock.doneThrowing
    await mock.doneAsync
    mock[1]
    VoidMemberServiceMock.sharedDone
    mock.transientDone

    #expect(acted == ["done", "doneThrowing", "doneAsync", "subscript", "sharedDone", "transientDone"])
}

@Test private func `perform alone satisfies associated types bound to void`() {
    let mock = AssociatedResultServiceMock<Void>()
    var acted: [String] = []
    Perform(mock).item { acted.append("item") }
    Perform(mock).subscriptGet(.any) { _ in acted.append("subscript") }
    Perform(mock).load { acted.append("load") }
    Perform(mock).redeem(.any) { _ in acted.append("redeem") }

    mock.item
    mock[1]
    mock.load()
    mock.redeem(AliasedToken(raw: 1))

    #expect(acted == ["item", "subscript", "load", "redeem"])
}

@Test private func `perform does not satisfy members that return a value`() {
    enum Failure: Error { case stubbed }
    let mock = AliasedResultServiceMock()
    Perform(mock).findThrowing {}
    #expect(throws: MockError.unstubbed("findThrowing")) { try mock.findThrowing() }
    Perform(mock).anything {}
    #expect(throws: MockError.unstubbed("anything")) { try mock.anything() }

    Perform(mock).runThrowing {}
    Given(mock).runThrowing().willThrow(Failure.stubbed)
    #expect(throws: Failure.stubbed) { try mock.runThrowing() }
}
