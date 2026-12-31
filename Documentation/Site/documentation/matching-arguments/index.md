---
title: "Match and capture arguments"
description: "Choose which calls a stub or a check applies to, and read the arguments of recorded calls."
group: Guides
order: 2
---

# Match and capture arguments

A matcher takes the place of each argument in `Given`, `Perform`, and `Verify`. It decides which calls the line applies to.

| Matcher | Matches |
| --- | --- |
| `.any` | Every argument |
| `.value(x)` | An argument equal to `x`. The type must be `Equatable`. |
| `.value(x, by: areEqual)` | An argument that your closure says is equal to `x` |
| `.matching { … }` | An argument for which your closure returns `true` |
| `.sameInstance(object)` | The same object, compared with `===` |
| `.capturing(captor)` | Every argument, and keeps it for you |

```swift
import Mocksmith
import MocksmithTesting
import Testing

struct Order {
    let id: String
    let total: Int
}

@Mockable
protocol Shop {
    func discount(for order: Order) -> Int
    func notify(_ city: String)
}
```

```swift
let shop = ShopMock()
Given(shop).discount(for: .any).willReturn(0)
Given(shop).discount(for: .matching { $0.total > 100 }).willReturn(10)
Given(shop).discount(for: .value(Order(id: "VIP", total: 0), by: { $0.id == $1.id })).willReturn(50)

#expect(shop.discount(for: Order(id: "A", total: 5)) == 0)
#expect(shop.discount(for: Order(id: "B", total: 500)) == 10)
#expect(shop.discount(for: Order(id: "VIP", total: 5)) == 50)
```

<!-- separate example -->

## Capture arguments

Use a captor when it is easier to look at an argument than to describe it:

```swift
let shop = ShopMock()
let cities = ArgumentCaptor<String>()
Given(shop).notify(.any)

shop.notify("Toronto")
shop.notify("Montreal")

Verify(shop, 2).notify(.capturing(cities))
#expect(cities.values == ["Toronto", "Montreal"])
#expect(cities.lastValue == "Montreal")
```

A captor keeps arguments only when the `Verify` or `VerifyInOrder` that uses it succeeds: once for each matching call, in call order. In stubs, actions, and `Calls`, it keeps nothing.

## Arguments with special types

- **Variadic parameters** are one array: `func total(_ values: Int...)` matches `.value([1, 2, 3])`.
- **`inout` parameters** match the value at the start of the call.
- **`@autoclosure` parameters** are evaluated once, when the call is recorded, and match by their value. An error that one throws reaches the caller, if the requirement can throw it.
- **Closures that don't escape** have no matcher. See [Run actions and callbacks](/docs/mocksmith-swift/documentation/running-callbacks/).

To read arguments without checking a count, use [`Calls`](/docs/mocksmith-swift/documentation/verifying-calls/#look-at-calls-without-checking-them).
