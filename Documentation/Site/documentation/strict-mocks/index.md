---
title: "Strict mocks and default results"
description: "What a mock does with a call that has no stub, and how to relax it for one mock."
group: Learn
order: 1
---

# Strict mocks and default results

A mock is strict: it does not make up a result. If the code under test makes a call that the test did not prepare for, the mock throws an error or stops the test. The code never continues with a `nil` or a `0` that nobody asked for.

## What a call without a stub does

| Requirement | Result |
| --- | --- |
| `throws` without an error type | Throws `MockError.unstubbed` |
| Doesn't throw, `rethrows`, or `throws(SomeError)` | Stops the test process with a message that names the member |
| Initializer | Works, and is recorded |

The second kind stops the process because Swift gives the mock no legal way to report the problem to its caller.

An error that the code under test catches does not fail the test. If the code uses `try?` or handles errors, also [verify the calls](/docs/mocksmith-swift/documentation/verifying-calls/).

## Allow a call that returns nothing

A `Void` requirement needs permission too, but no value. `Given` alone lets it succeed. `Perform` does the same and also runs your code.

```swift
import Mocksmith
import MocksmithTesting
import Testing

@Mockable
protocol Analytics {
    func track(_ event: String)
    func sessionID() -> String?
}
```

```swift
let analytics = AnalyticsMock()
Given(analytics).track(.any)

analytics.track("launch")
Verify(analytics, 1).track(.value("launch"))
```

## Relax one mock

Some mocks only fill a parameter, and stubbing every call to them hides what the test is about. Give such a mock default results when you create it:

```swift
let quiet = AnalyticsMock(defaults: .voidAndOptional)

quiet.track("launch")
#expect(quiet.sessionID() == nil)
Verify(quiet, 1).track(.any)
```

- `.void` lets requirements that return nothing succeed.
- `.voidAndOptional` also returns `nil` for optional results.

Defaults cover instance members that don't throw: methods, properties, setters, and subscripts. The real result type decides, so a type alias or an associated type that stands for `Void` or an optional counts too. Throwing and static members stay strict, and calls are recorded as usual. A stub always wins over a default.

Keep the strict mocks for the behavior under test.
