---
title: "Test async code"
description: "Keep an async call waiting, resume it when the test is ready, and wait for a call from another task."
group: Guides
order: 4
---

# Test async code

You stub and verify an `async` requirement like any other. This page is about time: what happens while a call waits, and when a call arrives.

A test that shares a mock between tasks needs a `Sendable` protocol, as here. Its mock is then `Sendable` too.

```swift
import Mocksmith
import MocksmithTesting
import Testing

enum FetchError: Error {
    case cancelled
}

@Mockable
protocol Feed: Sendable {
    func fetch(_ key: String) async throws(FetchError) -> String
    func refresh() async
}
```

## Keep a call waiting

To test a loading state, the call must not finish before the test has looked. `willSuspend` holds each call until you resume it:

```swift
let feed = FeedMock()
let control = Given(feed).fetch(.any).willSuspend().control
let task = Task { try await feed.fetch("news") }

try await control.waitUntilCalled(timeout: .seconds(1))
// The call has started and has no result yet. Check the loading state here.
control.resume(returning: "Hello")

#expect(try await task.value == "Hello")
```

- Calls resume in the order in which they arrived. `pendingCount` says how many wait.
- Resume with `returning:`, `throwing:`, or `with:` and a `Result`. `resume` returns `false` if no call waits.
- Add `then…` methods for the calls after it, such as `.willSuspend().thenReturn("again")`.
- The controller is a `PendingCall<Arguments, Output, Failure>`, if you need to store it in a property.

<!-- separate example -->

## Test cancellation

A waiting call ignores cancellation, so you decide when it ends. For a throwing requirement, choose the error that a cancelled call throws:

```swift
let feed = FeedMock()
let control = Given(feed).fetch(.any)
    .willSuspend(cancellation: .fail(with: .cancelled))
    .control
let task = Task { try await feed.fetch("news") }

try await control.waitUntilCalled(timeout: .seconds(1))
task.cancel()

await #expect(throws: FetchError.cancelled) { try await task.value }
```

The cancelled call still counts in `callCount`, and no longer waits.

<!-- separate example -->

## Wait for a call

The code under test can make a call from a task that you can't await. Wait until the mock has recorded it:

```swift
let feed = FeedMock(defaults: .void)
Task { await feed.refresh() }

try await Calls(feed).refresh().waitForCount(1, timeout: .seconds(1))
Verify(feed, 1).refresh()
```

`waitForCount` throws `MockWaitError.timedOut` when the time is over. To report a failure at the line of the check instead, use `expectCount`:

```swift
await Calls(feed).refresh().expectCount(1, timeout: .seconds(1))
```

A recorded call has started, not finished. Its `Perform` action can still be running, and a call held by `willSuspend` may not be ready to resume. For the second case, wait with `waitUntilCalled` of its controller.

## Actors and isolation

A mock keeps the isolation of its protocol, such as `@MainActor` or `Actor`. `Given`, `Perform`, and `Verify` work from outside the actor, so only the call itself needs `await`.

Recording, matchers, and `Perform` actions run where the requirement runs, before the call returns or suspends. For an `async` requirement, that place is:

| Requirement | Runs on |
| --- | --- |
| In a protocol isolated to an actor or a global actor | The mock's actor |
| Marked `nonisolated`, or in a mock whose parent has no isolation | The caller's actor, for calls on the mock itself |
| Marked `@concurrent`, or any other without isolation | No actor, as for every such function in Swift |

Calls that start in order on one actor are recorded in order. In the last case, don't rely on the order of calls from different tasks.
