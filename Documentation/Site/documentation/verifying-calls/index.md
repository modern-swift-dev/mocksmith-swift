---
title: "Verify calls and their order"
description: "Check how often a mock was called, in which order, and that nothing else happened."
group: Guides
order: 3
---

# Verify calls and their order

Every mock records its calls. `Verify` compares them with a count and matchers, and reports a failure at the line of the check.

```swift
import Mocksmith
import MocksmithTesting
import Testing

@Mockable
protocol Repository {
    func load(_ id: Int) throws -> String
    func save(_ item: String)
}

@Mockable
protocol Notifier {
    func notify(_ message: String)
}
```

## Check how often

```swift
let repository = RepositoryMock()
Given(repository).save(.any)

repository.save("a")
repository.save("b")

Verify(repository, 2).save(.any)
Verify(repository, .atLeast(1)).save(.value("a"))
Verify(repository, .between(1, 3)).save(.any)
Verify(repository, .never).save(.value("c"))
```

A count is a number, `.never`, `.exactly`, `.atLeast`, `.atMost`, or `.between`.

## Check that nothing else happened

A successful `Verify` marks the calls that it matched. `VerifyNoMoreInteractions` fails if a call without a mark is left:

```swift
VerifyNoMoreInteractions(repository)
```

<!-- separate example -->

## Check the order

`VerifyInOrder` checks calls across several mocks:

```swift
let repository = RepositoryMock(defaults: .void)
let notifier = NotifierMock(defaults: .void)

repository.save("draft")
notifier.notify("saved")
repository.save("final")

VerifyInOrder { order in
    order.expect(repository).save(.value("draft"))
    order.expect(notifier).notify(.any)
}

VerifyInOrder(.relaxed) { order in
    order.expect(repository).save(.value("draft"))
    order.expect(repository).save(.value("final"))
}
```

The first expectation can match any call. By default, each later one must match the very next call on the mocks that take part. With `.relaxed`, other calls can happen in between. They stay without a mark, so `VerifyNoMoreInteractions` still reports them.

Pass a mock type, such as `NotifierMock.self`, to include [static members](/docs/mocksmith-swift/documentation/static-members/).

<!-- separate example -->

## Look at calls without checking them

`Calls` reads the history and marks nothing. Use it to read an argument, or to [wait for a call](/docs/mocksmith-swift/documentation/testing-async-code/#wait-for-a-call) from another task:

```swift
let repository = RepositoryMock(defaults: .void)
repository.save("draft")

let saves = Calls(repository).save(.any)
#expect(try saves.onlyArgument == "draft")
#expect(saves.lastArgument == "draft")
```

With several parameters, a recorded call is a tuple with the local names of the parameters. A parameter without a name of its own is labeled by its position: `argument0` in a method or an initializer, and `index0` in a subscript.

<!-- separate example -->

## Reset a mock

`resetMock` clears recorded calls, stubs, and actions. Pass scopes to clear only some of them:

```swift
let repository = RepositoryMock()
Given(repository).load(.any).willReturn("item")
_ = try repository.load(1)

resetMock(repository, scopes: [.invocations])

Verify(repository, .never).load(.any)
#expect(try repository.load(2) == "item")
```

The scopes are `.invocations`, `.stubs`, and `.actions`. A `Given` sequence that you kept in a variable has no effect after its stubs are reset. Pass a mock type to reset its static members.
