---
title: "Mock Objective-C protocols"
description: "Mock an @objc protocol, including its optional requirements."
group: Guides
order: 11
---

# Mock Objective-C protocols

On Apple platforms, `@Mockable` works with `@objc` protocols that inherit from `NSObjectProtocol`. The mock is a subclass of `NSObject` and keeps the selectors, so Objective-C code can call it. Optional methods, properties, and subscripts are part of the mock.

```swift
import Foundation
import Mocksmith
import MocksmithTesting
import Testing

@objc
@Mockable
protocol PlayerDelegate: NSObjectProtocol {
    @objc(playerDidFinishItem:) optional func didFinish(_ item: Int)
    @objc optional var title: String? { get }
}
```

```swift
let delegate = PlayerDelegateMock()
Given(delegate).title.willReturn("Intro")
Given(delegate).didFinish(.any)

let player: any PlayerDelegate = delegate
#expect(player.title == "Intro")
player.didFinish?(1)

Verify(delegate, 1).didFinish(.value(1))
```

## Requirements that NSObject already has

- A protocol that restates `description`, `debugDescription`, `hash`, or `isEqual(_:)` makes them strict, like any other member. Stub them before something prints, hashes, or compares the mock.
- Requirements that conflict with other `NSObject` members, such as `responds(to:)` or `hashValue`, are an error.
- A required `init()` replaces the one of `NSObject`. It never fails or throws, even if a parent protocol allows it. An `@objc` protocol can't require a throwing `init()`.
