---
title: "Stub results and errors"
description: "Return values, throw errors, and compute results from the arguments of a call."
group: Guides
order: 1
---

# Stub results and errors

Use `Given` to say what a requirement returns or throws. The examples on this page use this protocol:

```swift
import Mocksmith
import MocksmithTesting
import Testing

enum CatalogError: Error {
    case offline
}

@Mockable
protocol Catalog {
    func title(for id: Int) throws(CatalogError) -> String
    func price(of id: Int) async -> Int
    var currency: String { get }
}
```

## Return a value

```swift
let catalog = CatalogMock()
Given(catalog).title(for: .value(7)).willReturn("Atlas")
Given(catalog).currency.willReturn("CAD")

#expect(try catalog.title(for: 7) == "Atlas")
#expect(catalog.currency == "CAD")
```

`.value(7)` matches one argument. [Match and capture arguments](/docs/mocksmith-swift/documentation/matching-arguments/) lists the other matchers.

<!-- separate example -->

## Return something different each time

Outcomes are used in order, and the last one repeats. Mix values and errors with `then…` methods:

```swift
let catalog = CatalogMock()
Given(catalog).title(for: .any)
    .willReturn("Cached")
    .thenThrow(.offline)
    .thenReturn("Fresh")

#expect(try catalog.title(for: 1) == "Cached")
#expect(throws: CatalogError.offline) { try catalog.title(for: 1) }
#expect(try catalog.title(for: 1) == "Fresh")
#expect(try catalog.title(for: 1) == "Fresh")
```

`willReturn("a", "b")` and `willThrow(first, second)` take several outcomes at once. If you already have `Result` values, pass them to `willResolve`.

<!-- separate example -->

## Compute the result from the arguments

```swift
let catalog = CatalogMock()
let titles = [1: "Atlas", 2: "Globe"]
Given(catalog).title(for: .any).willAnswer { id throws(CatalogError) in
    guard let title = titles[id] else { throw .offline }
    return title
}
Given(catalog).price(of: .any).willAnswer { id in id * 100 }

#expect(try catalog.title(for: 2) == "Globe")
#expect(await catalog.price(of: 3) == 300)
```

An answer for an `async` requirement can use `await`. It runs outside the mock's lock, so it can call the mock again. A synchronous answer also receives the [callbacks](/docs/mocksmith-swift/documentation/running-callbacks/) of the call.

<!-- separate example -->

## Combine a general and a specific stub

The stub with the most matchers other than `.any` wins. Between equal ones, the newest wins. You can then set a fallback for all tests and refine it in one of them:

```swift
let catalog = CatalogMock()
Given(catalog).price(of: .value(7)).willReturn(70)
Given(catalog).price(of: .any).willReturn(0)

#expect(await catalog.price(of: 7) == 70)
#expect(await catalog.price(of: 8) == 0)
```

## See also

- [Stubbing methods](/docs/mocksmith-swift/documentation/stubbing-methods/): which methods each kind of requirement has.
- [Test async code](/docs/mocksmith-swift/documentation/testing-async-code/): keep a call waiting until the test resumes it.
- [Mock noncopyable types](/docs/mocksmith-swift/documentation/noncopyable-types/): results that can't be stored.
