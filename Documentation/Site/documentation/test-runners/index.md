---
title: "Report failures in Swift Testing and XCTest"
description: "Choose the adapter for your test runner, and use both in one package."
group: Guides
order: 13
---

# Report failures in Swift Testing and XCTest

Mocks, stubs, and matchers are the same for both runners. Only the adapter differs: it reports a failed `Verify` to the runner, at the line of the check.

| Runner | Product | Reports with |
| --- | --- | --- |
| Swift Testing | `MocksmithTesting` | `Issue.record` |
| XCTest | `MocksmithXCTest` | `XCTFail` |

```swift
import Mocksmith
import MocksmithXCTest
import XCTest

@Mockable
protocol Greeter {
    func greeting(for name: String) -> String
}

final class GreeterTests: XCTestCase {
    func testGreets() {
        let greeter = GreeterMock()
        Given(greeter).greeting(for: .value("Taylor")).willReturn("Hello, Taylor")

        XCTAssertEqual(greeter.greeting(for: "Taylor"), "Hello, Taylor")
        Verify(greeter, 1).greeting(for: .value("Taylor"))
    }
}
```

## Checks that the adapters add

Both adapters add checks to `Calls` and to the controller of a [waiting call](/docs/mocksmith-swift/documentation/testing-async-code/):

- `expectCount(_:timeout:)` and `expectCalled(count:timeout:)` wait, and report a failure when the time is over.
- `requireOnlyArgument()` and `requireLastArgument()` return an argument. If there is none, they report one failure and end the test.

## Use both runners in one target

Put the tests of each runner in their own files, and import only one adapter in each. Then turn on this feature for the target. Without it, Swift resolves the added checks in the same way in every file, so some would report to the wrong runner.

```swift title="Package.swift"
swiftSettings: [.enableUpcomingFeature("MemberImportVisibility")]
```

If a file must import both adapters, write the module name: `MocksmithTesting.Verify(…)`.
