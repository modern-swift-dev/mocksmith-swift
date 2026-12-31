---
title: "How mocks are generated"
description: "What the build plugin does, what a mock is named, and when to use the macro instead."
group: Learn
order: 2
---

# How mocks are generated

`MocksmithBuildPlugin` reads your source files before each compilation and writes a mock for every `@Mockable` protocol. The mocks are Swift files in the build folder. You don't commit them, and you don't run another tool.

## Names and access levels

`Service` gives you `ServiceMock`. A mock has the access level of its protocol, including one that comes from an enclosing `public` or `package` extension. Backticks stay only where the new name needs them: `` `Type` `` becomes `TypeMock`, and `` `Weather Service` `` becomes `` `Weather ServiceMock` ``.

## What the plugin needs

Add the plugin to the target that declares the protocol. The protocol must be at the top level of a file, outside `#if`, and `internal`, `package`, or `public`. The generated file must be able to see the types that it uses.

## Use the macro for private and nested protocols

A generated file can't see a `private`, `fileprivate`, or nested protocol, and the plugin rejects one inside `#if`. Let the compiler expand the mock in place for these:

```swift
import Mocksmith

@Mockable(.macro)
private protocol WeatherService {
    func temperature(for city: String) async throws -> Double
}
```

This mode does not need the plugin, unless the protocol [inherits requirements](/docs/mocksmith-swift/documentation/inherited-protocols/) from another one. Prefer the plugin where you can: the compiler then does not have to expand each mock again.

## Public mocks and imports

In a target that enables `InternalImportsByDefault`, the plugin adds the public imports that public mocks need. A file with a public `.macro` protocol must itself use `public import Mocksmith`.

The plugin can't tell which module declares a type that has no source code, such as `Date`. If a public mock uses one, the plugin keeps every public import of the file, and Swift warns about those that nothing uses. If your target treats warnings as errors, move that protocol to a file without other public imports.

## Incremental builds

The plugin compares the content of your files with the last build, and reads them again only when they change. A mock that stays the same keeps its date, so Swift does not compile it again. Remove the build folder to start over.

On macOS, the plugin runs a generator that is part of the package. On Linux, it builds the generator from source first.

> With `--build-system native` on macOS, Swift Package Manager can skip the plugin when only the content of a file changes. Tests then pass against old mocks. Use the default build system, or set `MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1`.
