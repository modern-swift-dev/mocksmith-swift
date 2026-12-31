# Mocksmith

Mocksmith creates protocol mocks for Swift tests. Mark a protocol with `@Mockable`, and a build plugin generates its mock before each compilation. There is no generated source to commit.

**[Read the documentation](https://modern-swift-dev.github.io/docs/mocksmith-swift/)** for the guides, the supported protocol syntax, and the API reference.

## Install

Add the package:

```swift title="Package.swift"
dependencies: [
    .package(
        url: "https://github.com/modern-swift-dev/mocksmith-swift.git",
        from: "1.0.0"
    )
]
```

Add `Mocksmith`, one adapter for your test runner, and the build plugin to your test target:

```swift title="Package.swift"
.testTarget(
    name: "AppTests",
    dependencies: [
        .product(name: "Mocksmith", package: "mocksmith-swift"),
        .product(name: "MocksmithTesting", package: "mocksmith-swift"),
        // or: .product(name: "MocksmithXCTest", package: "mocksmith-swift")
    ],
    plugins: [
        .plugin(name: "MocksmithBuildPlugin", package: "mocksmith-swift"),
    ]
)
```

Mocksmith supports Swift 6.4 on Linux and iOS 18, macOS 15, tvOS 18, and watchOS 11 or newer. For an app in an Xcode project, see [Use Mocksmith in an Xcode project](https://modern-swift-dev.github.io/docs/mocksmith-swift/documentation/xcode-projects/).

## Use

```swift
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

The [samples](samples/README.md) are tests that show each feature.

## Contribute

See [CONTRIBUTING.md](CONTRIBUTING.md). Mocksmith takes inspiration from [SwiftyMocky](https://github.com/MakeAWishFoundation/SwiftyMocky). It is available under the [MIT license](LICENSE).
