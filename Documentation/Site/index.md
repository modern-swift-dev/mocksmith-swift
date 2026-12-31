---
title: "Mocksmith"
description: "Replace the dependencies of your code in tests with mocks that Swift generates and checks."
---

<a id="content"></a>
<a id="strict-mocks-checked-by-the-compiler"></a>
<a id="latest-release"></a>

Code that calls a server, a database, or a sensor is hard to test. A mock takes the place of that dependency: it returns what the test needs, and it records how the code under test used it. Writing mocks by hand is slow, and they fall behind when a protocol changes.

Mocksmith generates them. Mark a protocol with `@Mockable`, and a build plugin writes its mock before each compilation. Swift then checks the names, arguments, and result types that your test uses.

<a id="stub-call-verify"></a>
<a id="assertions-use-recorded-invocations"></a>
<a id="recorded-call-compared-with-the-expectation"></a>
<a id="expected"></a>
<a id="recorded"></a>
<a id="expected-heading"></a>
<a id="recorded-heading"></a>

```swift title="WeatherServiceTests.swift"
import Mocksmith
import MocksmithTesting

@Mockable
protocol WeatherService {
    func temperature(for city: String) async throws -> Double
}

@Test func readsTheTemperature() async throws {
    let weather = WeatherServiceMock()
    Given(weather).temperature(for: .value("Toronto")).willReturn(20)

    let value = try await weather.temperature(for: "Toronto")

    #expect(value == 20)
    Verify(weather, 1).temperature(for: .value("Toronto"))
}
```

`Given` says what a call returns. `Verify` checks that the call happened. A call that the test did not prepare for fails, so a mock never makes up a result.

## When not to use it

- **A small fake is enough.** For a protocol with one or two requirements, or one that only returns fixed values, a hand-written type can be easier to read.
- **The dependency is not a protocol.** Mocksmith mocks protocols, not classes, structs, or free functions.
- **The protocol inherits from one without source code.** A parent protocol from the SDK or a binary framework can't be read. Wrap it in a protocol of your own.
- **The protocol uses syntax that Mocksmith can't generate**, such as a distributed actor or an operator. See [supported syntax and limits](/docs/mocksmith-swift/documentation/supported-syntax/).

<a id="enough-control-for-real-test-suites"></a>
<a id="typed-from-protocol-to-assertion"></a>
<a id="strict-until-you-say-otherwise"></a>
<a id="modern-swift-requirements"></a>
<a id="control-over-time"></a>
<a id="swift-64-across-apple-and-linux"></a>

## Compared with a hand-written mock

Swift Testing and XCTest have no mocks of their own. The usual choice is to write a type that conforms to the protocol.

| | Hand-written mock | Mocksmith |
| --- | --- | --- |
| A requirement changes | You update the mock | The next build does |
| Recorded calls | You add arrays and counters | Every call, with typed arguments |
| A call that the test did not expect | Depends on what you wrote | Fails the test |
| Async calls that finish on demand | You manage continuations | [`willSuspend`](/docs/mocksmith-swift/documentation/testing-async-code/) |
| Setup | None | A package, a build plugin, and swift-syntax |

<a id="the-examples-are-package-tests"></a>
<a id="read-the-guides"></a>
<a id="open-the-source"></a>

## Next steps

- [Get started](/docs/mocksmith-swift/documentation/getting-started/): add the package and write a first test.
- [Strict mocks and default results](/docs/mocksmith-swift/documentation/strict-mocks/): what happens when a call has no stub.
- [Stub results and errors](/docs/mocksmith-swift/documentation/stubbing-results/): the task you will do most.
