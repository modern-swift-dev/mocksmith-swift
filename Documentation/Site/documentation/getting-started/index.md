---
title: "Getting started"
description: "Add Mocksmith to a package and write a first test with a mock."
group: Start
---

<a id="content"></a>
<a id="your-first-recorded-call"></a>

# Getting started

<a id="xcode-projects"></a>

Add the package, generate a mock, and check one call. This guide is for a Swift package. For an app in an Xcode project, first read [Use Mocksmith in an Xcode project](/docs/mocksmith-swift/documentation/xcode-projects/).

<a id="requirements"></a>

## Installation

Add the package to your dependencies:

```swift title="Package.swift"
.package(
    url: "https://github.com/modern-swift-dev/mocksmith-swift.git",
    from: "{{version}}"
)
```

Add three things to your test target: `Mocksmith`, one adapter for your test runner, and the build plugin.

```swift title="Package.swift"
.testTarget(
    name: "AppTests",
    dependencies: [
        .product(name: "Mocksmith", package: "mocksmith-swift"),
        .product(name: "MocksmithTesting", package: "mocksmith-swift")
    ],
    plugins: [
        .plugin(name: "MocksmithBuildPlugin", package: "mocksmith-swift")
    ]
)
```

For XCTest, use `MocksmithXCTest` instead of `MocksmithTesting`. Use [exactly one of them](/docs/mocksmith-swift/documentation/test-runners/).

Add the plugin to every target that declares an `@Mockable` protocol. If the protocol is in your app or library target, that target needs `Mocksmith` and the plugin too.

> Mocksmith needs swift-syntax 604. If another package needs an older one, Swift Package Manager can't resolve them together, or it selects an older Mocksmith without a message. When mocks behave in an unexpected way, check the version in `Package.resolved`.

<a id="first-call-snapshot"></a>

## Write a first test

Mark the protocol with `@Mockable`. The mock is named after it: `WeatherService` gives you `WeatherServiceMock`.

```swift title="WeatherServiceTests.swift"
import Mocksmith
import MocksmithTesting
import Testing

@Mockable
protocol WeatherService {
    func temperature(for city: String) async throws -> Double
}

@Test func readsTheTemperature() async throws {
    let weather = WeatherServiceMock()
    Given(weather).temperature(for: .value("Toronto")).willReturn(20)

    let result = try await weather.temperature(for: "Toronto")

    #expect(result == 20)
    Verify(weather, 1).temperature(for: .value("Toronto"))
}
```

<a id="recording"></a>
<a id="comparison"></a>
<a id="comparison-workflow"></a>
<a id="recorded-call-compared-with-the-expectation"></a>
<a id="expected"></a>
<a id="recorded"></a>
<a id="expected-heading"></a>
<a id="recorded-heading"></a>

## What the test does

1. `Given` registers a result for calls whose city equals `"Toronto"`.
2. The test calls the mock like any other `WeatherService`. In your own tests, the code under test does this.
3. `Verify` checks that the mock received exactly one such call. To read the [recorded calls](/docs/mocksmith-swift/documentation/verifying-calls/) yourself, use `Calls`.

A call for another city has no result, so it throws `MockError.unstubbed`. A requirement that can't throw stops the test process instead. [Strict mocks and default results](/docs/mocksmith-swift/documentation/strict-mocks/) explains why, and how to relax it.

## Next steps

- [Stub results and errors](/docs/mocksmith-swift/documentation/stubbing-results/)
- [Match and capture arguments](/docs/mocksmith-swift/documentation/matching-arguments/)
- [Verify calls and their order](/docs/mocksmith-swift/documentation/verifying-calls/)
