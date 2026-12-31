---
title: "Run actions and callbacks"
description: "Run code when a mock is called, and call the closures that it receives."
group: Guides
order: 5
---

# Run actions and callbacks

`Perform` runs your code when a matching call happens. Use it for effects, such as calling a completion handler. One call runs one action: if several match, the same rule as [for stubs](/docs/mocksmith-swift/documentation/stubbing-results/#combine-a-general-and-a-specific-stub) selects it.

```swift
import Mocksmith
import MocksmithTesting
import Testing

@Mockable
protocol Downloader {
    func start(_ id: Int, completion: (Int) -> Void)
    func fetch(completion: @escaping (Int) -> Void)
    func cancel(_ id: Int)
}
```

## Run code for a call

```swift
let downloader = DownloaderMock()
var cancelled: [Int] = []
Perform(downloader).cancel(.any) { id in cancelled.append(id) }

downloader.cancel(3)

#expect(cancelled == [3])
```

For a requirement that returns nothing, `Perform` is also the permission to make the call. A requirement that returns a value still needs `Given`.

<!-- separate example -->

## Call a closure during the call

A closure that does not escape exists only while the call runs. `Perform` receives it after the ordinary arguments, and so does `willAnswer` for a requirement that is not `async`. It has no matcher, and the mock does not keep it:

```swift
let downloader = DownloaderMock()
Perform(downloader).start(.value(4)) { id, completion in completion(id * 10) }

var result = 0
downloader.start(4) { result = $0 }

#expect(result == 40)
Verify(downloader, 1).start(.value(4))
```

Write the type of such a parameter in full. The plugin reads source text and can't see that a type alias stands for a closure: `func run(_ body: Handler)` gives a mock that does not compile, and `func run(_ body: (Int) -> Void)` works. `@escaping Handler` and `Handler?` work too.

<!-- separate example -->

## Call an escaping closure later

An `@escaping` closure is an ordinary argument. Keep it, and call it when the test needs it:

```swift
let downloader = DownloaderMock()
var completions: [(Int) -> Void] = []
Perform(downloader).fetch(completion: .any) { completions.append($0) }

var result = 0
downloader.fetch { result = $0 }
#expect(result == 0)

completions[0](9)
#expect(result == 9)
```

Initializers and subscripts [can't have](/docs/mocksmith-swift/documentation/supported-syntax/#not-supported) closures that don't escape.
