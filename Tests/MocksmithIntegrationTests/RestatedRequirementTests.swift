import Foundation
import Mocksmith
import MocksmithTesting
import Testing

enum RestatedError: Error {
    case failed
}

enum OtherRestatedError: Error {
    case failed
}

struct RestatedToken: ~Copyable {
    let raw: Int
}

// MARK: - Effects

protocol EffectfulRequirements {
    var property: Int { get async throws }
    var typed: Int { get throws(RestatedError) }
    subscript(_ index: Int) -> Int { get throws }
    func throwing() throws -> Int
    func asynchronous() async -> Int
    func typedThrowing() throws(RestatedError) -> Int
    func oneEffectEach() async -> Int
    func differentErrors() throws(RestatedError) -> Int
}

protocol PlainRequirements {
    var property: Int { get }
    var typed: Int { get }
    subscript(_ index: Int) -> Int { get }
    func throwing() -> Int
    func asynchronous() -> Int
    func typedThrowing() -> Int
    func oneEffectEach() throws -> Int
    func differentErrors() throws(OtherRestatedError) -> Int
}

@Mockable protocol EffectfulThenPlain: EffectfulRequirements, PlainRequirements {}
@Mockable protocol PlainThenEffectful: PlainRequirements, EffectfulRequirements {}
@Mockable protocol EffectfulRestated: EffectfulRequirements {
    var property: Int { get }
    var typed: Int { get }
    subscript(_ index: Int) -> Int { get }
    func throwing() -> Int
    func asynchronous() -> Int
    func typedThrowing() -> Int
    func oneEffectEach() throws -> Int
}

@Test private func `restated requirements have the weakest effects in any parent order`() {
    let first = EffectfulThenPlainMock()
    Given(first).property.willReturn(1)
    Given(first).typed.willReturn(2)
    Given(first).subscriptGet(.value(0)).willReturn(3)
    Given(first).throwing().willReturn(4)
    Given(first).asynchronous().willReturn(5)
    Given(first).typedThrowing().willReturn(6)
    Given(first).oneEffectEach().willReturn(7)
    Given(first).differentErrors().willReturn(8)
    let firstValues = [
        first.property, first.typed, first[0], first.throwing(), first.asynchronous(), first.typedThrowing(),
        first.oneEffectEach(), first.differentErrors()
    ]
    #expect(firstValues == [1, 2, 3, 4, 5, 6, 7, 8])

    let second = PlainThenEffectfulMock()
    Given(second).property.willReturn(1)
    Given(second).typed.willReturn(2)
    Given(second).subscriptGet(.value(0)).willReturn(3)
    Given(second).throwing().willReturn(4)
    Given(second).asynchronous().willReturn(5)
    Given(second).typedThrowing().willReturn(6)
    Given(second).oneEffectEach().willReturn(7)
    Given(second).differentErrors().willReturn(8)
    let secondValues = [
        second.property, second.typed, second[0], second.throwing(), second.asynchronous(), second.typedThrowing(),
        second.oneEffectEach(), second.differentErrors()
    ]
    #expect(secondValues == [1, 2, 3, 4, 5, 6, 7, 8])

    let restated = EffectfulRestatedMock()
    Given(restated).property.willReturn(1)
    Given(restated).throwing().willReturn(2)
    Given(restated).asynchronous().willReturn(3)
    let restatedValues: [Int] = [restated.property, restated.throwing(), restated.asynchronous()]
    #expect(restatedValues == [1, 2, 3])
    Verify(restated, 1).throwing()
}

protocol UntypedLoading {
    func load() throws -> Int
}

protocol TypedLoading {
    func load() throws(RestatedError) -> Int
}

@Mockable protocol UntypedThenTyped: UntypedLoading, TypedLoading {}
@Mockable protocol TypedThenUntyped: TypedLoading, UntypedLoading {}

/// Compiles only while the witness declares the typed error.
private func typedFailure(of mock: UntypedThenTypedMock) -> RestatedError? {
    do {
        _ = try mock.load()
        return nil
    } catch {
        return error
    }
}

private func typedFailure(of mock: TypedThenUntypedMock) -> RestatedError? {
    do {
        _ = try mock.load()
        return nil
    } catch {
        return error
    }
}

@Test private func `a typed error is kept over an untyped one`() {
    let first = UntypedThenTypedMock()
    Given(first).load().willThrow(.failed)
    #expect(typedFailure(of: first) == .failed)

    let second = TypedThenUntypedMock()
    Given(second).load().willThrow(.failed)
    #expect(typedFailure(of: second) == .failed)
}

// swiftformat:disable opaqueGenericParameters
protocol AssociatedErrorLoading {
    associatedtype Failure: Error
    var value: Int { get throws(Failure) }
    func load() throws(Failure) -> Int
    func load<E: Error>(_ error: E.Type) throws(E) -> Int
    func update<E: Error>(_ error: E.Type) throws(E) -> Int
}

typealias RestatedAlias = RestatedError

protocol ConcreteErrorLoading {
    var value: Int { get throws(RestatedAlias) }
    func load() throws(RestatedError) -> Int
    func load<F: Error>(_ error: F.Type) throws(F) -> Int
    @discardableResult func update<F: Error>(_ error: F.Type) throws -> Int
}

// swiftformat:enable opaqueGenericParameters

@Mockable protocol AssociatedThenConcrete: AssociatedErrorLoading, ConcreteErrorLoading where Failure == RestatedError {}
@Mockable protocol ConcreteThenAssociated: ConcreteErrorLoading, AssociatedErrorLoading where Failure == RestatedError {}

/// Compiles only while every witness declares the typed error.
private func typedFailures(of mock: AssociatedThenConcreteMock) -> [RestatedError] {
    var errors: [RestatedError] = []
    do {
        _ = try mock.value
    } catch {
        errors.append(error)
    }
    do {
        _ = try mock.load()
    } catch {
        errors.append(error)
    }
    do {
        _ = try mock.load(RestatedError.self)
    } catch {
        errors.append(error)
    }
    do {
        try mock.update(RestatedError.self)
    } catch {
        errors.append(error)
    }
    return errors
}

private func typedFailures(of mock: ConcreteThenAssociatedMock) -> [RestatedError] {
    do {
        _ = try mock.update(RestatedError.self)
        return []
    } catch {
        return [error]
    }
}

@Test private func `a typed error is kept whatever its name in each declaration`() {
    let first = AssociatedThenConcreteMock()
    Given(first).value.willThrow(.failed)
    Given(first).load().willThrow(.failed)
    Given(first).load(Parameter<RestatedError.Type>.any).willThrow(.failed)
    Given(first).update(Parameter<RestatedError.Type>.any).willThrow(.failed)
    #expect(typedFailures(of: first).count == 4)

    let second = ConcreteThenAssociatedMock()
    Given(second).update(Parameter<RestatedError.Type>.any).willThrow(.failed)
    #expect(typedFailures(of: second).count == 1)
}

// MARK: - Equivalent spellings

struct SugaredValue {}

protocol SugaredSpellings {
    associatedtype Item
    func done()
    func optional(_ value: Int?) -> String?
    func item(_ value: Item) -> [Item]
    func table(_ value: [String: Int], then: @escaping (Int) -> Void)
    func existential(_ value: any Sendable)
    func generic(_ value: some Any) -> Int
    func constrained(_ key: some Hashable) -> Int
}

// Formatting would spell these like the requirements above.
// swiftformat:disable void redundantVoidReturnType typeSugar opaqueGenericParameters simplifyGenericConstraints
// swiftlint:disable redundant_void_return syntactic_sugar void_return
protocol ExplicitSpellings {
    associatedtype Item
    func done() -> Void
    func optional(_ value: Optional<Int>) -> Optional<String>
    func item(_ value: Self.Item) -> Array<Self.Item>
    func table(_ value: Dictionary<String, Swift.Int>, then: @escaping (_ count: Int) -> ())
    func existential(_ value: Sendable)
    func generic<Value>(_ value: Value) -> Int
    func constrained<Key>(_ key: Key) -> Int where Key: Hashable
}

// swiftlint:enable redundant_void_return syntactic_sugar void_return
// swiftformat:enable void redundantVoidReturnType typeSugar opaqueGenericParameters simplifyGenericConstraints

@Mockable protocol SugaredThenExplicit: SugaredSpellings, ExplicitSpellings {}
@Mockable protocol ExplicitThenSugared: ExplicitSpellings, SugaredSpellings {}

@Test private func `equivalent spellings make one requirement`() {
    let first = SugaredThenExplicitMock<Int>()
    Given(first).done()
    Given(first).optional(.value(1)).willReturn("one")
    Given(first).item(.value(2)).willReturn([2])
    Given(first).table(.any, then: .any)
    Given(first).existential(.any)
    Given(first).generic(Parameter<String>.any).willReturn(3)
    Given(first).constrained(.value("key")).willReturn(4)
    first.done()
    first.table([:]) { _ in }
    first.existential(1)
    #expect(first.optional(1) == "one")
    #expect(first.item(2) == [2])
    #expect(first.generic("text") == 3)
    #expect(first.constrained("key") == 4)
    Verify(first, 1).done()

    let second = ExplicitThenSugaredMock<Int>()
    Given(second).done()
    Given(second).optional(.value(1)).willReturn("one")
    Given(second).generic(Parameter<String>.any).willReturn(3)
    second.done()
    #expect(second.optional(1) == "one")
    #expect(second.generic("text") == 3)
    Verify(second, 1).done()
}

typealias RestatedID = String
typealias RestatedResult<Value> = Result<Value, any Error>
typealias RestatedHandler = (RestatedID) -> Void
typealias RestatedConstraint = Hashable & Sendable

protocol AliasedSpellings {
    associatedtype Item
    typealias Items = [Item]
    typealias Table<Key: Hashable> = [Key: Item]
    var items: Items { get }
    func identify(_ id: RestatedID) -> RestatedResult<Int>
    func table(_ table: Table<RestatedID>) -> Items
    func handle(_ handler: @escaping RestatedHandler)
    func constrained(_ value: some RestatedConstraint)
}

protocol UnaliasedSpellings {
    associatedtype Item
    var items: [Item] { get }
    func identify(_ id: String) -> Result<Int, any Error>
    func table(_ table: [String: Item]) -> [Item]
    func handle(_ handler: @escaping (String) -> Void)
    func constrained(_ value: some Hashable & Sendable)
}

@Mockable protocol AliasedThenUnaliased: AliasedSpellings, UnaliasedSpellings {}
@Mockable protocol UnaliasedThenAliased: UnaliasedSpellings, AliasedSpellings {}

@Test private func `a type alias is the type it stands for`() throws {
    let first = AliasedThenUnaliasedMock<Int>()
    Given(first).items.willReturn([1])
    Given(first).identify(.value("id")).willReturn(.success(2))
    Given(first).table(.any).willReturn([3])
    #expect(first.items == [1])
    #expect(try first.identify("id").get() == 2)
    #expect(first.table(["key": 1]) == [3])

    let second = UnaliasedThenAliasedMock<Int>()
    Given(second).items.willReturn([4])
    Given(second).identify(.value("id")).willReturn(.success(5))
    #expect(second.items == [4])
    #expect(try second.identify("id").get() == 5)
}

// swiftformat:disable opaqueGenericParameters redundantTypedThrows
protocol ErrorSpellings {
    associatedtype Failure: Error
    func generic<E: Error>(_ body: () throws(E) -> Int) -> Int
    func associated(_ body: () throws(Failure) -> Int) -> Int
    func untyped(_ body: () throws -> Int) -> Int
    func never(_ body: () -> Int) -> Int
    func send(_ value: sending some Equatable) -> Int
}

protocol OtherErrorSpellings {
    associatedtype Failure: Error
    func generic<F: Error>(_ body: () throws(F) -> Int) -> Int
    func associated(_ body: () throws(Self.Failure) -> Int) -> Int
    func untyped(_ body: () throws(any Error) -> Int) -> Int
    func never(_ body: () throws(Never) -> Int) -> Int
    func send<Value: Equatable>(_ value: sending Value) -> Int
}

// swiftformat:enable opaqueGenericParameters redundantTypedThrows

@Mockable protocol ErrorSpellingsChild: ErrorSpellings, OtherErrorSpellings {}

@Test private func `equal errors of closures make one requirement`() {
    let mock = ErrorSpellingsChildMock<RestatedError>()
    Given(mock).untyped().willReturn(1)
    Given(mock).send(Parameter<Int>.any).willReturn(2)
    #expect(mock.untyped { 0 } == 1)
    #expect(mock.send(3) == 2)
}

// MARK: - Initializers

protocol PlainInitializer {
    init(value: Int)
}

protocol FailableInitializer {
    init?(value: Int)
}

@Mockable protocol PlainThenFailable: PlainInitializer, FailableInitializer {}
@Mockable protocol FailableThenPlain: FailableInitializer, PlainInitializer {}

@Test private func `a nonfailable initializer wins over a failable one`() {
    let first: PlainThenFailableMock = .init(value: 1)
    Verify(first, 1).initializer(value: .value(1))
    let second: FailableThenPlainMock = .init(value: 2)
    Verify(second, 1).initializer(value: .value(2))
}

// MARK: - Noncopyable markers

protocol MarkedNoncopyable {
    @MockNoncopyable var token: RestatedToken { get }
    @MockNoncopyable func inspect(_ token: borrowing RestatedToken) -> Int
}

protocol UnmarkedNoncopyable {
    var token: RestatedToken { get }
    func inspect(_ token: borrowing RestatedToken) -> Int
}

@Mockable protocol MarkedThenUnmarked: MarkedNoncopyable, UnmarkedNoncopyable {}
@Mockable protocol UnmarkedThenMarked: UnmarkedNoncopyable, MarkedNoncopyable {}

@Test private func `a noncopyable marker on any declaration is kept`() {
    let first = MarkedThenUnmarkedMock()
    Given(first).token.willProduce { RestatedToken(raw: 1) }
    Given(first).inspect(.any).willProduce { 2 }
    #expect(first.token.raw == 1)
    #expect(first.inspect(RestatedToken(raw: 0)) == 2)

    let second = UnmarkedThenMarkedMock()
    Given(second).token.willProduce { RestatedToken(raw: 3) }
    Given(second).inspect(.any).willProduce { 4 }
    #expect(second.token.raw == 3)
    #expect(second.inspect(RestatedToken(raw: 0)) == 4)
}

// MARK: - Variadic overloads

protocol VariadicOverloads {
    init(value: Int)
    init(value: Int...)
    subscript(_ value: Int) -> Int { get }
    subscript(_ value: Int...) -> Int { get }
    func record(_ value: Int) -> Int
    func record(_ value: Int...) -> Int
}

@Mockable protocol VariadicOverloadsChild: VariadicOverloads {}

@Test private func `variadic overloads are separate requirements`() {
    let mock = VariadicOverloadsChildMock(value: 1, 2)
    Given(mock).record(.value(1)).willReturn(10)
    Given(mock).record(.value([1, 2])).willReturn(20)
    Given(mock).subscriptGet(.value(1)).willReturn(30)
    Given(mock).subscriptGet(.value([1, 2])).willReturn(40)

    #expect(mock.record(1) == 10)
    #expect(mock.record(1, 2) == 20)
    #expect(mock[1] == 30)
    #expect(mock[1, 2] == 40)
    Verify(mock, 1).initializer(value: .value([1, 2]))
    Verify(mock, .never).initializer(value: .value(1))
}
