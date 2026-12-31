---
title: "Supported protocol syntax and limits"
description: "What a mocked protocol can contain, how to select overloads, and what Swift or Mocksmith does not allow."
group: Reference
order: 2
---

# Supported protocol syntax and limits

## Supported syntax

- Methods, properties, and subscripts, of an instance or a type
- `async`, `throws`, `throws(SomeError)`, and `rethrows`, also on getters
- Generic methods, initializers, and subscripts, with constraints
- Parameter packs with one parameter, `repeat each T`, and parameters whose whole type is `some Protocol`
- Associated types with constraints. Those without a fixed type become generic parameters of the mock: `RepositoryMock<String>`.
- Overloads, variadics, `inout`, and the `borrowing`, `consuming`, and `sending` modifiers
- `Self` and associated types anywhere in a signature
- Protocols with `AnyObject`, `Sendable`, `Actor`, `~Copyable`, availability, or a global actor
- Targets whose default isolation is `MainActor`

## Select an overload

Matchers and argument labels select most overloads. If methods or subscripts differ only in their result, pass the result type first:

```swift
import Mocksmith
import MocksmithTesting
import Testing

@Mockable
protocol Decoder {
    func decode() -> Int
    func decode() -> String
    func load<Value>(_ key: String) throws -> Value
    func run<R, E: Error>(_ body: () throws(E) -> R) throws(E) -> R
}
```

```swift
let decoder = DecoderMock()
Given(decoder).decode(returning: Int.self).willReturn(1)

let number: Int = decoder.decode()
#expect(number == 1)
Verify(decoder, 1).decode(returning: Int.self)
Verify(decoder, .never).decode(returning: String.self)
```

A generic type that no argument of the selector determines is passed in the same way. `Given` can often infer it from the value, but not from an error:

```swift
Given(decoder).load(.value("name")).willReturn("Ada")
Given(decoder).load(returning: Int.self, .any).willThrow(CancellationError())
```

It is labeled `returning:` if the result uses it, and after the generic parameter if not:

```swift
Given(decoder).run(eType: Never.self).willReturn(1)
```

These overloads are an error, because their selectors would be the same: those that differ only in `async`, in closures that don't escape, or in the argument types of [noncopyable](/docs/mocksmith-swift/documentation/noncopyable-types/) members, and a property and a method with the same name. A protocol also can't have both `subscript(i: Int)` and `subscript(i i: Int)`.

## Names that a mock uses itself

A mock declares `Given`, `Perform`, `Verify`, `Calls`, `MockState`, and `OrderExpect`, and with static members also `StaticGiven`, `StaticVerify`, and so on. This has three effects:

- Associated types, properties, and methods can't have these names. Properties can't be named `given` or `perform`.
- If a requirement uses a type of yours with such a name, write it with its module or enclosing type, or use a type alias: `func history() -> [PhoneApp.Calls]`.
- You can mock a method named `given()` or `perform()`, but call it through the protocol:

<!-- separate example -->

```swift
@Mockable
protocol Job {
    func perform()
}
```

```swift
let mock = JobMock(defaults: .void)
let job: any Job = mock
job.perform()
Verify(mock, 1).perform()
```

Other names of Mocksmith and Swift, such as `Count`, `Result`, or `Error`, are free for your types, except `Void` and `Never`. Don't start your own names with `_Mock_`.

## Not supported

| Syntax | What to do |
| --- | --- |
| Distributed actors | Mock a protocol in front of the actor |
| Operators | Require a named method, and write the operator in a protocol extension |
| `some` results | Swift does not allow them in a protocol |
| `[some P]` and other nested `some` parameters | Use a generic parameter |
| `~Escapable` types, such as `Span` | – |
| Noncopyable associated types | – |
| Integer generic parameters, `<let N: Int>` | – |
| `borrow` and `mutate` accessors | – |
| Closures that don't escape, in initializers and subscripts | – |
| Subscripts with a parameter pack and a setter | – |
| Superclass constraints, and constraints on `Self` such as `Element == Self` | – |
| `protocol Child: P<Int>` | Write `protocol Child: P where Item == Int` |
| Parents in the SDK, binary frameworks, or `#if` | See [inherited protocols](/docs/mocksmith-swift/documentation/inherited-protocols/) |

Most of these are an error that names the requirement. A parameter or result such as `Span` is not detected: the mock does not compile.

The [noncopyable](/docs/mocksmith-swift/documentation/noncopyable-types/#limits) and [Objective-C](/docs/mocksmith-swift/documentation/objective-c-protocols/) guides list what is special for those protocols.
