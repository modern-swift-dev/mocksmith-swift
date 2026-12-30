# Mocksmith

`Mocksmith` creates strict protocol mocks at compile time with Swift 6.4. Annotate protocols with `@Mockable`; the build plugin generates their implementations before compilation. It takes inspiration from [SwiftyMocky](https://github.com/MakeAWishFoundation/SwiftyMocky), without Sourcery or checked-in generated source files.

Source code, issues, and releases live in the canonical [modern-swift-dev/mocksmith-swift repository](https://github.com/modern-swift-dev/mocksmith-swift).

## Installation

Add the latest stable release of the package to a Swift 6.4 project:

```swift
dependencies: [
    .package(
        url: "https://github.com/modern-swift-dev/mocksmith-swift.git",
        from: "1.0.0"
    )
]
```

Then add `Mocksmith`, exactly one runner adapter, and the build plugin. Attach the plugin to every target that uses the default `@Mockable`:

```swift
.testTarget(
    name: "AppTests",
    dependencies: [
        .product(name: "Mocksmith", package: "mocksmith-swift"),
        .product(name: "MocksmithTesting", package: "mocksmith-swift"),
        // or: .product(name: "MocksmithXCTest", package: "mocksmith-swift")
    ],
    plugins: [
        .plugin(name: "MocksmithBuildPlugin", package: "mocksmith-swift"),
    ]
)
```

`@Mockable` defaults to `.buildPlugin`. The plugin generates complete mocks as Swift source before compilation, avoiding repeated compiler macro expansion of their implementations. It also resolves inherited protocols and composition aliases from the target and its reachable SwiftPM source dependencies.

A mock is named after its protocol: `Service` generates `ServiceMock`. Backticks stay only where the new name needs them, so `` `Type` `` generates `TypeMock` and `` `Weather Service` `` generates `` `Weather ServiceMock` ``.

The plugin must be attached to the target that declares each protocol, including SwiftPM dependency targets built from an Xcode app and [targets of an Xcode project](#xcode-projects). The default requires unconditional, top-level `internal`, `package`, or `public` protocols whose requirement types are accessible from the generated source file.

When migrating existing direct mocks, add the plugin to their declaring targets. For `private`, `fileprivate`, nested, or conditional direct protocols, explicitly opt into compiler macro expansion with `@Mockable(.macro)`:

```swift
@Mockable(.macro)
private protocol WeatherService {
    func temperature(for city: String) async throws -> Double
}
```

A mock has its protocol's access level, including one that comes from an enclosing `public` or `package` extension. In a target that enables `InternalImportsByDefault`, the plugin adds the public imports that public mocks need; a file with a public `.macro` protocol must itself use `public import Mocksmith`. If a public mock uses a type that the plugin can't read, such as `Date`, the plugin can't tell which module declares it, so it keeps every public import and Swift warns about the ones that nothing uses. Move that protocol to a file without other public imports if the target treats warnings as errors.

Direct protocols using `.macro` do not require the plugin. Protocols with custom inheritance still require it.

### Xcode projects

App, framework, and test targets of an `.xcodeproj` can use the plugin too:

1. Choose **File > Add Package Dependencies…** and enter `https://github.com/modern-swift-dev/mocksmith-swift.git`.
2. Link `Mocksmith` to every target that uses `@Mockable`, and one runner adapter to the test target.
3. In each of those targets, open **Build Phases > Run Build Tool Plug-ins** and add `MocksmithBuildPlugin`.

Xcode asks you to trust the plugin and the macro on the first build. For unattended `xcodebuild` runs, pass `-skipPackagePluginValidation -skipMacroValidation`.

Inherited protocols can be declared in the same target or in any other target of the same project. Xcode gives plugins no package sources and no build settings, so a parent is reported as unresolvable when it is declared in:

- a package product, including a local package, or another `.xcodeproj`;
- another target that sets its own `PRODUCT_MODULE_NAME` instead of deriving it from the product name.

In those cases, declare the `@Mockable` child protocol in a package target that has the plugin, where parents in package dependencies do resolve. Mocks have their protocol's access level, so make the protocol `public` to use its mock from the project.

### Incremental builds

Incremental builds compare snapshots of the declaration sources that resolution read before invoking the Swift parser. The cache checks source contents, including additions and removals, and invalidates when the generator changes. Unchanged mocks retain their output timestamp. The cache lives in the plugin work directory; removing build artifacts triggers a fresh generation. Implementation edits in files that also contain declarations may still require parsing, even when the generated mocks stay the same.

On macOS, the plugin runs the bundled universal generator as a prebuild command. This avoids an Xcode issue that hashes per-target build commands in dictionary order, invalidating the build description even when no inputs changed. Only generated Swift files go into the prebuild output directory; the generation cache stays outside it. Other hosts build the generator from source and use a regular build command. The generator receives every reachable source module, but reads only those that inherited-protocol resolution reaches through imports.

With `--build-system native` on macOS, SwiftPM may not rerun the prebuild command when only file contents change, so tests can pass against stale mocks. Use the default build system, or set `MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1` to build the generator from source.

### Supported versions

The package supports Swift 6.4 on Linux and iOS 18, macOS 15, tvOS 18, and watchOS 11 or newer.

Mocksmith depends on swift-syntax 604.x (`604.0.0..<605.0.0`). A package that also depends on a library limited to an earlier swift-syntax can't use this version: resolution fails, or, with a loose requirement such as `from: "1.0.0"`, SwiftPM silently selects an older Mocksmith release. If mocks behave unexpectedly, check the selected version in `Package.resolved`. The bundled macOS generator doesn't depend on the version your package resolves.

## Documentation

Guides and examples live in [Documentation/Site](Documentation/Site). The [central documentation repository](https://github.com/modern-swift-dev/docs) owns the shared Astro theme, builds the guides and DocC API reference, and publishes them daily. For local builds and previews, follow the [docs README](https://github.com/modern-swift-dev/docs/blob/main/README.md).

The [Mocksmith documentation site](https://modern-swift-dev.github.io/docs/mocksmith-swift/) has the
[documentation hub](https://modern-swift-dev.github.io/docs/mocksmith-swift/documentation/),
[getting-started guide](https://modern-swift-dev.github.io/docs/mocksmith-swift/documentation/getting-started/),
and [code examples](https://modern-swift-dev.github.io/docs/mocksmith-swift/examples/). The generated API
documentation is available by module: [Mocksmith](https://modern-swift-dev.github.io/docs/mocksmith-swift/documentation/api/mocksmith/documentation/mocksmith/),
[MocksmithCombine](https://modern-swift-dev.github.io/docs/mocksmith-swift/documentation/api/mocksmithcombine/documentation/mocksmithcombine/),
[MocksmithTesting](https://modern-swift-dev.github.io/docs/mocksmith-swift/documentation/api/mocksmithtesting/documentation/mocksmithtesting/),
and [MocksmithXCTest](https://modern-swift-dev.github.io/docs/mocksmith-swift/documentation/api/mocksmithxctest/documentation/mocksmithxctest/).

The shared documentation theme is maintained in the central documentation repository. The generated DocC pages use
Swift DocC's standard JavaScript and automatic color-scheme behavior.

Build an importable DocC bundle locally with a stable release version:

```sh
make docs-release VERSION=1.0.1
```

This creates `build/Mocksmith-Documentation-1.0.1.zip`, containing `Mocksmith.doccarchive`, `MocksmithCombine.doccarchive`, `MocksmithTesting.doccarchive`, and `MocksmithXCTest.doccarchive` beneath a versioned top-level folder. Unzip it, then open any `.doccarchive` in Xcode; it appears in Xcode's Imported Documentation browser.

For progressive, runnable examples covering basic through advanced mocking, see the
[samples guide](samples/README.md) or the site's [examples](https://modern-swift-dev.github.io/docs/mocksmith-swift/examples/).

## Basic usage

```swift
import Mocksmith
import MocksmithTesting

@Mockable
protocol WeatherService {
    var unit: String { get set }
    func temperature(for city: String) async throws -> Double
}

@Test func readsTheTemperature() async throws {
    let weather = WeatherServiceMock()

    Given(weather).temperature(for: .value("Toronto")).willReturn(20, 21)
    Given(weather).unit.willReturn("C")
    Given(weather).unit(set: .any)
    Perform(weather).temperature(for: .any) { city in print(city) }

    let value = try await weather.temperature(for: "Toronto")
    weather.unit = "F"

    #expect(value == 20)
    Verify(weather, 1).temperature(for: .value("Toronto"))
    Verify(weather, 1).unit(set: .value("F"))
}
```

Mocks are strict by default. For setup-oriented tests, opt into per-instance
defaults for unstubbed nonthrowing `Void` members, and optionally optional
results. Calls are still recorded and verified normally; throwing and static
requirements always remain strict.

```swift
let relaxed = WeatherServiceMock(defaults: .voidAndOptional)
```

Mocks can be configured inline. Required initializer calls are recorded before
the synchronous configuration closure runs:

```swift
let service = ServiceMock(seed: seed) {
    Given($0).load().willReturn(value)
}
```

Return sequences and throw sequences each consume values in order, then repeat the final outcome. Throwing members can mix typed outcomes in one registration:

```swift
Given(service).load(.any)
    .willReturn(cached)
    .thenThrow(.offline)
    .thenReturn(fresh)
```

[Stubbing methods](#stubbing-methods) lists what each member offers. When registrations overlap, the matcher with the most non-`.any` parameters wins; the newest registration wins a tie.

Answers compute each outcome from the current invocation arguments and can be mixed with fixed outcomes:

```swift
Given(service).lookup(.any)
    .willAnswer { key in cache[key] }
    .thenReturn(fallback)
    .thenAnswer { key in refresh(key) }

Given(service).fetch(.any).willAnswer { key in
    await remote.fetch(key)
}
```

Synchronous answers receive normal arguments plus any nonescaping callbacks. Async answers receive only recordable arguments, and execute outside the mock's lock. Throwing answers use Swift's ordinary `throws` closure type; typed-throws witnesses still reject errors outside their declared failure type. Noncopyable answer arguments are borrowed.

Recording, matchers, and `Perform` actions run where the requirement itself runs, before the call returns or suspends. For async requirements of `@MainActor`, other global-actor, and `Actor` protocols that is the mock's actor, so calls started in order from it are recorded in order. The same is true of an async requirement that is `nonisolated`, or that comes from a parent without isolation: calls on the mock itself then run on the caller's actor, unless the requirement is `@concurrent`. Any other async requirement without isolation leaves the caller's actor, as Swift does for any such function.

Retained async methods, getters, and subscripts can defer completion with `willSuspend()`. The returned controller records calls and resumes them FIFO:

```swift
let pending = Given(service).fetch(.any).willSuspend()
let control = pending.control
let task = Task { try await service.fetch("key") }

try await control.waitUntilCalled(timeout: .seconds(1))
control.resume(returning: "value")
let value = try await task.value
```

`control` is a public `PendingCall<Arguments, Output, Failure>` that can be stored without naming the underscored fluent sequence type. Cancellation is ignored by default, leaving the call pending for explicit resumption. Throwing requirements can instead use `willSuspend(cancellation: .fail(with: failure))`; such a cancelled call still counts toward `callCount` and `waitUntilCalled` but is no longer pending. `pendingCount` reports the calls still suspended, and each `resume` returns `false` without effect when none is pending. Deferred outcomes compose with `thenReturn`, `thenSucceed`, `thenThrow`, `thenAnswer`, `thenResolve`, and `thenSuspend`; the final deferred outcome repeats and concurrent calls remain FIFO. Resetting stubs prevents future selection without invalidating calls that are already pending. Transient noncopyable members do not retain values and therefore do not offer suspension controllers.

Throwing retained members can consume `Result` values directly, including suspended calls:

```swift
Given(service).fetch(.any)
    .willResolve(.success("cached"))
    .thenResolve(.failure(.unavailable))

control.resume(with: result)
```

The runtime channel types now include ephemeral arguments: `MockMember<Arguments, Ephemeral, Output>` and `TransientMockMember<Arguments, Ephemeral, Output>`. Direct runtime users should pass `Void` when no nonescaping callback payload exists.

### Stubbing methods

`Given` offers these methods for functions, property getters, and subscript getters. A `will…` method registers the first outcomes, and `then…` methods append to them. "Noncopyable" means a member on the [noncopyable channel](#noncopyable-requirements).

| Methods | Outcome | Available for |
| --- | --- | --- |
| `willReturn`, `thenReturn` | Returns the values in order. | Members that return a value and `async` `Void` members, except noncopyable ones. |
| `willSucceed`, `thenSucceed` | Returns normally. | `Void` members that are throwing, or `async` and not noncopyable. |
| `willThrow`, `thenThrow` | Throws the errors in order. | Members with `throws`, typed or untyped. |
| `willResolve`, `thenResolve` | Returns or throws each `Result` in order. | Throwing members, except noncopyable ones. |
| `willProduce`, `thenProduce` | Calls each closure for a new result. | Noncopyable members that return a value. |
| `willAnswer`, `thenAnswer` | Computes the outcome from the call's arguments. | Members with any method above, except `rethrows` members, parameter packs, and synchronous throwing `Void` subscripts. |
| `willSuspend`, `thenSuspend` | Leaves the call pending until you resume it. | `async` members, except noncopyable and `rethrows` ones. |
| `willPublish` | Returns a publisher that you control. It has no `then…` form. | Synchronous, nonthrowing members that return `AnyPublisher`, with [MocksmithCombine](#combine-publishers). |

Setters have none of these methods, and neither do `Void` members that are synchronous and nonthrowing, `rethrows`, or nonthrowing and noncopyable. `Given` alone lets those calls succeed; use `Perform` to run code for them. `Void` here means a result written as `Void` or `()`, or omitted; stub a type alias of `Void` as a value, with `willReturn(())`.

## Matching, capture, and reset

`Parameter<Value>` provides `.any`, `.value(_:)` for equatable values, `.value(_:by:)`, `.matching(_:)`, `.sameInstance(_:)`, and `.capturing(_:)`:

```swift
let cities = ArgumentCaptor<String>()
Verify(weather, .atLeast(1)).temperature(for: .capturing(cities))
let lastCity = cities.lastValue
VerifyNoMoreInteractions(weather)

resetMock(weather)                         // all state
resetMock(weather, scopes: [.invocations]) // selected state
resetMock(ServiceMock.self, scopes: [.stubs, .actions])
```

Resetting stubs detaches any fluent `Given` sequence still held: its later `then…` calls are ignored.

A captor records arguments only when the verification using it succeeds, once per matching
invocation, in call order. Stubs, actions, `Calls`, and failed verifications never capture.

Verification counts include integer literals, `.never`, `.exactly`, `.atLeast`, `.atMost`, and `.between`.
Successful verification marks matching calls; `VerifyNoMoreInteractions` reports any calls not covered by successful verification.

`Calls` provides an observational typed history without marking invocations as verified. Use it for synchronization or argument inspection, then verify separately:

```swift
let calls = Calls(weather).temperature(for: .value("Toronto"))
try await calls.waitForCount(1, timeout: .seconds(1))
let city = try calls.onlyArgument
Verify(weather, 1).temperature(for: .value(city))
```

Histories also provide optional `firstArgument`, `lastArgument`, and `argument(at:)` access. `waitForCount` requires an explicit timeout and throws `MockWaitError.timedOut` if the count is not reached. It returns by that timeout, or at once when its task is cancelled, even while a `Perform` action is still running.

A wait covers the recording of a call, not what follows it:

- A wait that starts after the call was recorded can return before that call's `Perform` action has finished.
- `waitForCount` can return just before a call held by `willSuspend` becomes resumable, in which case `resume` returns `false`. Use the control's `waitUntilCalled` for suspended calls.

With several parameters, a recorded call is a tuple labeled with the parameters' local names. A parameter without a name of its own, such as `_: Int` or one of two parameters both named `x`, is labeled by position instead: `argument0` in methods and initializers, `index0` in subscripts.

When importing a runner adapter, waits and required arguments can report directly at the caller:

```swift
await calls.expectCount(2, timeout: .seconds(1))
let latest = try calls.requireLastArgument()
await control.expectCalled(count: 1, timeout: .seconds(1))
```

## Property state

Generated mocks expose controllers for retained properties. Get-only properties remain test-mutable through their controller, while assignments to get/set mock properties update the same state:

```swift
let token = MockState(keychain).token(initial: nil)
token.value = "new-token"

let status = MockState(repository).status(initial: .success(.ready))
status.fail(with: .unavailable)

let shared = MockState(ServiceMock.self).sharedValue(initial: 1)
```

An assignment updates the state first, then runs the matching `Perform` action, whichever was registered first. A newer `MockState` replaces an older one.

Property state supports synchronous, async, throwing, instance, and static getters. Transient noncopyable properties are excluded because their values cannot be retained. Resetting invocations preserves controller values; stub and action resets disconnect the corresponding property behavior.

## Combine publishers

Apple clients can add the optional `MocksmithCombine` product to replace `CurrentValueSubject` setup for requirements returning `AnyPublisher`:

```swift
import MocksmithCombine

let snapshots = Given(repository).snapshots.willPublish(current: initial)
snapshots.send(next)
snapshots.finish()
```

`PublisherControl` also supports typed failures with `fail(_:)` or `send(completion:)`. The v1 helper intentionally targets synchronous, nonthrowing retained stubs returning `AnyPublisher`.

Strict in-order verification can span instance and static mocks:

```swift
VerifyInOrder { order in
    order.expect(repository).load(.value(id))
    order.expect(cache).save(.value(item))
    order.expect(NotifierMock.self).notify()
}
```

The first expectation may match anywhere in participating mocks' history. Each later expectation must match the immediate next participating invocation; calls before the first, after the last, and on mocks without expectations are ignored.

Pass `.relaxed` when other calls on participating mocks may happen in between. Later expectations then match the next matching invocation, skipping any that don't match:

```swift
VerifyInOrder(.relaxed) { order in
    order.expect(repository).load(.value(id))
    order.expect(cache).save(.value(item))
}
```

Skipped invocations stay unverified, so `VerifyNoMoreInteractions` still reports them.

## Static members and subscripts

```swift
Given(ServiceMock.self).make(.value(2)).willReturn("two")
Given(mock).subscriptGet(.value("answer")).willReturn(42)
Given(mock).subscriptSet(.value("answer"), value: .value(43))

Verify(ServiceMock.self, 1).make(.value(2))
Verify(mock, 1).subscriptGet(.value("answer"))
```

Subscript selectors use the parameter names as labels, even where Swift has none: `subscript(i: Int)` is called as `mock[1]` but selected with `subscriptGet(i:)`. Declare `subscript(_ i: Int)` for an unlabelled selector. A protocol can't declare both `subscript(i: Int)` and `subscript(i i: Int)`; rename one of the parameters.

Static state is isolated by concrete mock metatype and generic specialization. Required initializers construct without stubbing, record their arguments, and can be checked with `Verify(mock).initializer(...)`. Generic initializers and value-pack initializers use the same typed verification selector.

### Static mocks and parallel tests

Static mock state lives in a process-wide registry, so tests that run in parallel and use the same static mock see each other's stubs and calls. Swift Testing runs tests in parallel by default; give each test its own registry with the `.isolatedStaticMocks` trait:

```swift
@Test(.isolatedStaticMocks) func makesTwo() {
    Given(ServiceMock.self).make(.value(2)).willReturn("two")
    #expect(ServiceMock.make(2) == "two")
}

@Suite(.isolatedStaticMocks) struct ServiceTests { /* each test gets its own registry */ }
```

From XCTest or any async code, scope the registry yourself:

```swift
func testMakesTwo() async {
    await withIsolatedStaticMocks {
        Given(ServiceMock.self).make(.value(2)).willReturn("two")
        XCTAssertEqual(ServiceMock.make(2), "two")
    }
}
```

The isolated registry is a task-local value: it covers the test body, its child tasks, and `Task { }` started inside it. Calls made from `Task.detached`, Dispatch queues, or threads that don't inherit task-local values use the process-wide registry instead.

## Noncopyable requirements

Use `@MockNoncopyable` when a requirement mentions a named noncopyable type. Requirements that syntactically use `~Copyable` are selected automatically:

```swift
struct Token: ~Copyable { let raw: Int }

@Mockable
protocol TokenService: ~Copyable {
    @MockNoncopyable
    func inspect(_ token: borrowing Token) -> Int
}

let mock = TokenServiceMock()
Given(mock).inspect(.matching { $0.raw == 7 }).willProduce({ 1 })
Verify(mock, 1).inspect()
```

These members use a transient channel: arguments are borrowed and never retained, `.any` and `.matching` select a producer, and `willProduce` sequences repeat their final producer. `Perform` receives borrowed arguments. Post-call verification is count-only, so `.inspect()` takes no argument matchers. Overloads that differ in argument labels are told apart by passing `()` for a label, and overloads that differ in result type by `returning:`:

```swift
Verify(mock, 1).subscriptGet(name: ())
Verify(mock, .never).initializer(token: ())
Verify(mock, 1).make(returning: Token.self)
```

Overloads that differ only in argument types are diagnosed, because count-only helpers cannot tell them apart. `Parameter<Value>` supports noncopyable values; `.value` and captors remain copyable-only.

## Supported protocol syntax

`@Mockable` supports:

- instance and static methods, properties, and subscripts;
- read-only/read-write properties and subscripts, including async, untyped/typed-throwing getters and static or generic subscripts;
- sync/async methods, untyped throws, typed throws, and `rethrows`;
- generic methods, initializers, and subscripts with constraints;
- standard value packs, plus parameters whose whole type is `some Protocol`;
- associated and primary associated types with constraints, where only types without a fixed definition become generic parameters of the mock;
- overloads, variadics, `inout` snapshots, and copyable ownership modifiers;
- `Self`, associated types, and dependent `Self.Associated` paths anywhere in a signature, including generic clauses, `some` parameters, and typed errors;
- `AnyObject`, `Sendable`, `Actor`, `~Copyable`, protocol/member availability, and global-actor isolation;
- targets that set `MainActor` default isolation, including parents from modules that don't.

Methods and subscripts that differ only in their return type take a leading `returning:` metatype in every helper:

```swift
Given(mock).make(returning: Int.self).willReturn(1)
Verify(mock, 1).make(returning: String.self)
Given(mock).subscriptGet(returning: Int.self, .value(0)).willReturn(1)
```

A generic parameter that a helper's arguments cannot determine is passed as a metatype too. It is labeled `returning:` when the result mentions it, and after the parameter otherwise. For `func build<S: RangeReplaceableCollection>(_ element: S.Element) -> S`:

```swift
Verify(mock, 1).build(returning: [Int].self, .value(1))
```

`Given` can usually infer the metatype from the stubbed value, but not from an error:

```swift
Given(mock).load(.any).willReturn("text")
Given(mock).load(returning: String.self, .any).willThrow(error)
```

The same goes for a parameter that only a closure or a typed error determines, as in `func run<R, E: Error>(_ body: () throws(E) -> R) throws(E) -> R`:

```swift
Given(mock).run(eType: Never.self).willReturn(1)
```

Overloads whose helpers would still be identical are diagnosed: overloads that differ only in `async`, in nonescaping closure parameters, or in the argument types of noncopyable members, whose count-only helpers do not record them, and a property and a method sharing a name.

Nonescaping callback values are forwarded synchronously to `Perform` and are never retained; remaining arguments stay matchable and verifiable:

```swift
Perform(mock).load(.value(4)) { key, completion in completion(key + 1) }
mock.load(4) { value in print(value) }
```

This applies to `rethrows` too. Multiple ordinary nonescaping closure parameters are supported. Nonescaping initializer and subscript closures remain unsupported because an initializer or subscript cannot safely retain or replay them. An `@autoclosure` parameter is evaluated once when the call is recorded, then matched and verified as its value. An error it throws reaches the caller when the requirement can throw it, including on `rethrows` members.

An `@escaping` callback stays escaping in `Perform` and `willAnswer`, so a test can keep it and complete it later. Variadic and `inout` closures are recorded like other arguments:

```swift
var completions: [(Int) -> Void] = []
Perform(api).fetch(completion: .any) { completions.append($0) }
```

Generation reads source syntax and cannot see through type aliases. Spell out the type of a nonescaping closure parameter: with `typealias Handler = (Int) -> Void`, `func run(_ body: Handler)` generates code that does not compile, while `func run(_ body: (Int) -> Void)` works. `@escaping Handler` and `Handler?` parameters work as they are.

## Inherited protocols and composition aliases

Attach `@Mockable` to the child protocol. The build plugin recursively collects requirements from parent protocols in the same package or a reachable SwiftPM source dependency and emits the complete mock directly as Swift source:

```swift
protocol Parent {
    func inherited(_ value: Int) -> String
}

@Mockable
protocol Child: Parent {
    init(seed: Int)
    func own() -> Int
}
```

`ChildMock` includes parent and child methods, properties, subscripts, initializers, typed DSL builders, channels, and resets. `protocol Child where Self: Parent` works like `protocol Child: Parent`. A requirement stated by several of these protocols gets one member, which is synchronous, nonthrowing, or nonfailable if any declaration is. A child can fix an inherited associated type with a requirement such as `where Entity == User`, a type alias, or by redeclaring a requirement with a concrete type; the mock then has no generic parameter for it. Methods with different results stay overloads if they could restate the inherited one in several ways. If such a method's result can't meet the constraints of the associated type, use a `where` clause to say what the type is. Composition aliases work through an annotated protocol:

```swift
typealias Combined = ParentA & ParentB

@Mockable
protocol CombinedService: Combined {}
```

External parents need no extra macro arguments:

```swift
import ExternalServices

@Mockable
protocol LocalService: ExternalServices.Service {}
```

A parent file's `#if` around an `import` is evaluated with the child target's compilation flags. If only the parent's target defines the flag, the mock can't see the module, so import it in the child's file.

Inherited mocks must be unconditional, top-level `internal`, `package`, or `public` protocols, and their requirement types must be visible from generated source. Parent protocols from another package must be `public`. Types keep the meaning they have where the requirement is declared: when another type of the same name is visible in the generated source, the mock names the type with its module. If the plugin can't tell which module declares it, because that module has no readable source, it reports an error; write the module name in the requirement then. Do the same if generated code finds a type ambiguous, which happens when your file and a parent's file import different modules without readable source that declare the same name. The plugin also sees through type aliases when it compares requirements, except for aliases that are nested in a type or come from a module without readable source; spell those the same way in every declaration. Use `@Mockable(.macro)` for `private`, `fileprivate`, nested, or conditional direct protocols.

## Objective-C protocols

On Apple platforms, `@Mockable` supports `@objc` protocols inheriting `NSObjectProtocol`, including optional methods, properties, and subscripts. Generated mocks subclass `NSObject`, preserve Objective-C attributes/selectors, and provide the normal strict typed DSL. This support is unavailable on Linux.

Required initializers call `super.init()`. A required `init()` overrides the one of `NSObject`, so it neither fails nor throws, even if the requirement allows it; an `@objc` protocol can't require a throwing `init()` at all. Requirements that restate `description`, `debugDescription`, `hash`, or `isEqual(_:)` override the `NSObject` member and are as strict as any other: stub them before anything prints, hashes, or compares the mock. Requirements that conflict with other `NSObject` members, such as `responds(to:)` or `hashValue`, are diagnosed.

## Strict behavior

Generated mocks are strict unless constructed with `defaults: .void` or `.voidAndOptional`. Those opt-in policies supply only unstubbed, nonthrowing instance `Void` members and, for `.voidAndOptional`, optional results; properties, setters, and subscripts follow the same rule. The member's real result type decides, so type aliases, generic parameters, and associated types that stand for `Void` or an optional count too. Calls still record normally. Value-returning members otherwise need a matching `Given`; `Perform` also satisfies `Void` members, including getters and subscripts, because it installs the required `Void` outcome, which applies only when no `Given` stub matches. Throwing and static members always remain strict. Untyped throwing members throw `MockError.unstubbed`. Nonthrowing, `rethrows`, and incompatible typed-throws members stop with a precise precondition failure because they cannot legally throw a framework error. Required initializers are the only unstubbed exception.

Use `.void` for setup mocks whose unstubbed nonthrowing `Void` requirements should be no-ops, and `.voidAndOptional` when unstubbed optional results should additionally return `nil`. Strict remains the default for behavior under test.

## Test runners

`MocksmithTesting.Verify` records a failed `VerificationResult` with `Testing.Issue.record` and the caller's `SourceLocation`. `MocksmithXCTest.Verify` uses `XCTFail(_:file:line:)`. Their call-history and pending-call assertion extensions report to the same runner. A failed `requireOnlyArgument` or `requireLastArgument` is one failure at the caller, and it ends the test with the error `#require` or `XCTUnwrap` throws. If both adapters are imported, qualify `Verify` with the module name and keep identically named assertion extensions in files that import only one runner adapter. A test target that links both adapters should also enable the `MemberImportVisibility` upcoming feature (`swiftSettings: [.enableUpcomingFeature("MemberImportVisibility")]`); without it, Swift resolves those extensions the same way in every file regardless of its imports, so some files call the other runner's assertion.

## Swift 6.4 limits

Distributed actors are unsupported. Protocol requirements cannot use opaque `some` results in Swift; `some` input parameters are supported when `some` is the whole parameter type, not nested as in `[some P]`. Mocksmith doesn't support noncopyable associated types and diagnoses them precisely. Non-escapable values are unsupported: `~Escapable` protocols, generic parameters, and associated types are diagnosed, while a parameter or result such as `Span` makes the generated code fail to compile. Parameter packs currently require one pack parameter, spelled `repeat each T`, and named noncopyable types require `@MockNoncopyable`.

Operator requirements, integer generic parameters (`<let N: Int>`), and `borrow` and `mutate` accessors are unsupported. For an operator, require a named method and implement the operator in a protocol extension. Properties cannot be named `given` or `perform`, which every mock declares. Methods named `given()` or `perform()` are mocked, but calling them on the mock type itself is ambiguous with the mock's own methods, so call them through the protocol:

```swift
let service: any Service = mock
service.perform()
```

Your types can have the names of Mocksmith's and Swift's own types, such as `Count`, `Result`, or `Error`; only a type of your own named `Void` or `Never` is taken for Swift's when a requirement uses it. A mock declares types named `Given`, `Verify`, `Calls`, `MockState`, `OrderExpect`, and `Perform`, and with static members also `StaticGiven`, `StaticVerify`, and so on. Associated types, properties, and methods can't have these names, and a requirement that uses another type with such a name is diagnosed. Write that type with its module or enclosing type, or use a type alias:

```swift
@Mockable
protocol PhoneService {
    func history() -> [PhoneApp.Calls]
}
```

The mock's generic parameter for an associated type `Item` is named `_Mock_Item`; don't use the prefix `_Mock_` in names of your own.

Inherited protocol resolution requires ordinary, unconditional top-level Swift source reachable through the target's SwiftPM dependency graph or, in an Xcode project, declared in [the project's own targets](#xcode-projects). Binary XCFrameworks, SDK and precompiled modules, conditional declarations, macro-synthesized declarations, and dependency plugin-generated source are unsupported, and so are superclass constraints and other generic requirements on `Self`, such as `Element == Self`. A constrained parent such as `protocol Child: P<Int>` is unsupported too; write `protocol Child: P where Item == Int` instead. Members on the noncopyable channel have three more limits: generic or `some` members with several arguments, and members that combine a `borrowing` parameter with other parameters, need a single named wrapper parameter (or no `borrowing`, if that parameter is copyable), and parameter packs aren't supported. Transient requirements with nonescaping callbacks, nonescaping initializer and subscript closures, and settable parameter-pack subscripts remain excluded with targeted diagnostics.
