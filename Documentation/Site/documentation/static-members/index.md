---
title: "Mock static members, subscripts, and initializers"
description: "Stub and verify members of a type, and keep parallel tests from sharing them."
group: Guides
order: 7
---

# Mock static members, subscripts, and initializers

Some requirements belong to a type, or have no name to write after `Given`. Use the selectors on this page for them. The samples share this protocol:

```swift
import Mocksmith
import MocksmithTesting
import Testing

@Mockable
protocol Formatter {
    init(locale: String)
    static func make(_ value: Int) -> String
    subscript(_ key: String) -> Int { get set }
}
```

## Static members

Pass the mock type instead of a mock. Static members belong to the whole process, and Swift Testing runs tests at the same time. Give each test its own copy with the `.isolatedStaticMocks` trait:

```swift
@Test(.isolatedStaticMocks) func makesTwo() {
    Given(FormatterMock.self).make(.value(2)).willReturn("two")

    #expect(FormatterMock.make(2) == "two")
    Verify(FormatterMock.self, 1).make(.value(2))
}
```

The trait also works on a `@Suite`, for each test in it. In XCTest, or in other async code, wrap the body of the test:

```swift
await withIsolatedStaticMocks {
    Given(FormatterMock.self).make(.any).willReturn("many")
    #expect(FormatterMock.make(9) == "many")
}
```

The copy covers the test, its child tasks, and each `Task { }` that it starts. Code in `Task.detached`, on a Dispatch queue, or on another thread uses the members of the process.

Static members are always [strict](/docs/mocksmith-swift/documentation/strict-mocks/). Each generic specialization of a mock has its own.

<!-- separate example -->

## Subscripts

`subscriptGet` and `subscriptSet` stand for reading and writing:

```swift
let formatter = FormatterMock(locale: "en")
Given(formatter).subscriptGet(.value("width")).willReturn(42)
Given(formatter).subscriptSet(.value("width"), value: .any)

#expect(formatter["width"] == 42)
formatter["width"] = 43

Verify(formatter, 1).subscriptGet(.value("width"))
Verify(formatter, 1).subscriptSet(.any, value: .value(43))
```

They use the parameter names as labels, even where Swift has none. You call `subscript(i: Int)` as `mock[1]`, and select it with `subscriptGet(i:)`. Write `subscript(_ i: Int)` for a selector without a label.

<!-- separate example -->

## Initializers

A mock has the initializers that its protocol requires. They need no stub, and you can check their arguments:

```swift
let formatter = FormatterMock(locale: "en")
Verify(formatter, 1).initializer(locale: .value("en"))
```

An initializer can also take a closure that sets up the new mock:

```swift
let prepared = FormatterMock(locale: "fr") {
    Given($0).subscriptGet(.any).willReturn(0)
}
#expect(prepared["width"] == 0)
```
