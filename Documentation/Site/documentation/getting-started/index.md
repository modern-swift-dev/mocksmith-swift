---
title: "Getting started | Mocksmith"
description: "Install Mocksmith and write a first strict protocol mock."
---

<a id="content"></a>

Getting started

# Your first recorded call

Create a generated mock, register one result, call the original protocol member, then compare the recorded invocation with a typed expectation.

On this page

- [Requirements](/docs/mocksmith-swift/documentation/getting-started/#requirements)

- [Installation](/docs/mocksmith-swift/documentation/getting-started/#installation)

- [First call snapshot](/docs/mocksmith-swift/documentation/getting-started/#first-call-snapshot)

- [Recording](/docs/mocksmith-swift/documentation/getting-started/#recording)

- [Comparison workflow](/docs/mocksmith-swift/documentation/getting-started/#comparison)

## Requirements

Use Swift 6.4 or newer. Mocksmith supports Linux, iOS 18, macOS 15, tvOS 18, and watchOS 11 or newer.

## Installation

Add the current release to your package dependencies.

Package.swift

```swift
.package(
    url: "https://github.com/modern-swift-dev/mocksmith-swift.git",
    exact: "{{version}}"
)
```

Add `Mocksmith`, exactly one runner adapter, and the build plugin to your test target. This example uses Swift Testing. Choose `MocksmithXCTest` instead for XCTest.

Package.swift

```swift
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

`@Mockable` defaults to `.buildPlugin`, which generates complete mocks as Swift source before compilation and avoids repeated compiler macro expansion of their implementations. The plugin also resolves inherited protocols and composition aliases in the target's reachable SwiftPM source dependencies. Attach it to every target that uses the default `@Mockable`, including SwiftPM dependency targets built from an Xcode app.

The default requires unconditional, top-level `internal`, `package`, or `public` protocols whose requirement types are accessible from the generated source file. When migrating existing direct mocks, add the plugin to their declaring targets. For `private`, `fileprivate`, nested, or conditional direct protocols, explicitly use compiler macro expansion:

```swift
@Mockable(.macro)
private protocol WeatherService {
    func temperature(for city: String) async throws -> Double
}
```

Direct protocols using `@Mockable(.macro)` do not require the plugin. Protocols with custom inheritance still require it.

### Xcode projects

App, framework, and test targets of an `.xcodeproj` can use the plugin too:

1. Choose **File > Add Package Dependencies…** and enter `https://github.com/modern-swift-dev/mocksmith-swift.git`.

2. Link `Mocksmith` to every target that uses `@Mockable`, and one runner adapter to the test target.

3. In each of those targets, open **Build Phases > Run Build Tool Plug-ins** and add `MocksmithBuildPlugin`.

Xcode asks you to trust the plugin and the macro on the first build. For unattended `xcodebuild` runs, pass `-skipPackagePluginValidation -skipMacroValidation`.

Inherited protocols can be declared in the same target or in any other target of the same project. Xcode doesn't show plugins the sources of packages or other projects, or a custom `PRODUCT_MODULE_NAME`, so the build reports parents declared there as unresolvable. Declare such `@Mockable` protocols in a package target that has the plugin instead, and make them `public` to use their mocks from the project.

## First call snapshot

Mocksmith does not write snapshot files. Its snapshot of test behavior is the typed invocation history held by each mock. The test below registers a result, makes one call, and verifies the recorded argument.

WeatherServiceTests.swift

```swift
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

## Recording

`Calls` reads a member's invocation history without marking calls as verified. Use it when a test must wait for an async call or inspect captured arguments before the final assertion.

Inspecting call history

```swift
let calls = Calls(weather).temperature(for: .value("Toronto"))
try await calls.waitForCount(1, timeout: .seconds(1))

let city = try calls.onlyArgument
Verify(weather, 1).temperature(for: .value(city))
VerifyNoMoreInteractions(weather)
```

<a id="comparison"></a>

## Comparison workflow

- Use `Given` to register the outcome required by the test.

- Call the mock through the protocol API.

- Use `Verify` with a matcher and count. Add `VerifyNoMoreInteractions` when every call should be accounted for.

### Recorded call compared with the expectation

<a id="expected-heading"></a>

#### Expected

temperature(for: "Toronto")

count: exactly 1

<a id="recorded-heading"></a>

#### Recorded

temperature(for: "Toronto")

1 matching call

Mocks are strict by default. An unstubbed member declared `throws` without an error type reports `MockError.unstubbed`. Nonthrowing members, and those whose typed error can't be `MockError`, stop because their signatures have no legal error result. For setup-heavy tests, pass `defaults: .voidAndOptional` to relax only unstubbed nonthrowing `Void` and optional results.

[Continue to the examples](/docs/mocksmith-swift/examples/) for matchers, call sequences, and property state.
