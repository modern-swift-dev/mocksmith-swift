---
title: "Control Combine publishers"
description: "Return a publisher from a mock and send its values from the test."
group: Guides
order: 8
---

# Control Combine publishers

For a requirement that returns an `AnyPublisher`, `willPublish` returns a publisher that the test controls. You don't need a subject of your own.

Add the `MocksmithCombine` product to your test target. Combine exists only on Apple platforms.

```swift
import Combine
import Mocksmith
import MocksmithCombine
import MocksmithTesting
import Testing

@Mockable
protocol Repository {
    func snapshots() -> AnyPublisher<Int, Never>
}
```

```swift
let repository = RepositoryMock()
let snapshots = Given(repository).snapshots().willPublish(current: 1)

var received: [Int] = []
let subscription = repository.snapshots().sink { received.append($0) }
snapshots.send(2)
snapshots.finish()

#expect(received == [1, 2])
subscription.cancel()
```

- `willPublish(current:)` sends that value to each new subscriber first.
- For a publisher that can fail, end it with `fail(_:)` or `send(completion:)`.
- The requirement must be synchronous and must not throw. For others, return a publisher with [`willReturn`](/docs/mocksmith-swift/documentation/stubbing-results/).
