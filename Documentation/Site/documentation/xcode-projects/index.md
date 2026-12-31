---
title: "Use Mocksmith in an Xcode project"
description: "Add the package and the build plugin to the targets of an app project."
group: Guides
order: 12
---

# Use Mocksmith in an Xcode project

The app, framework, and test targets of an `.xcodeproj` can use the plugin.

1. Choose **File > Add Package Dependencies…** and enter `https://github.com/modern-swift-dev/mocksmith-swift.git`.
2. Link `Mocksmith` to every target that uses `@Mockable`. Link `MocksmithTesting` or `MocksmithXCTest` to the test target.
3. In each target that declares an `@Mockable` protocol, open **Build Phases > Run Build Tool Plug-ins** and add `MocksmithBuildPlugin`.

Xcode asks you to trust the plugin and the macro at the first build. A command-line build can't ask, so pass two options to `xcodebuild`:

```sh
xcodebuild test -scheme App -skipPackagePluginValidation -skipMacroValidation
```

## Inherited protocols

[A parent protocol](/docs/mocksmith-swift/documentation/inherited-protocols/) can be in the same target or in another target of the project. Xcode does not show plugins the source of packages and other projects, or the build settings. So the plugin can't find a parent in:

- a package, including a local one, or another `.xcodeproj`;
- a target of the project that sets its own `PRODUCT_MODULE_NAME`.

In these cases, declare the `@Mockable` child in a package target that has the plugin. Make the protocol `public`, and its mock is public too.
