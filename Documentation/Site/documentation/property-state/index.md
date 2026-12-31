---
title: "Control property state"
description: "Give a mock property a value that the test and the code under test can both change."
group: Guides
order: 6
---

# Control property state

A stub is enough for a property that the code only reads. When the code writes it and reads it back, use `MockState`. It gives the property a real value:

```swift
import Mocksmith
import MocksmithTesting
import Testing

enum SyncError: Error {
    case unavailable
}

@Mockable
protocol Session {
    var token: String? { get set }
    var user: String { get }
    var status: String { get throws(SyncError) }
}
```

```swift
let session = SessionMock()
let token = MockState(session).token(initial: nil)

session.token = "new"
#expect(token.value == "new")

token.value = nil
#expect(session.token == nil)
Verify(session, 1).token(set: .value("new"))
```

<!-- separate example -->

## Change a property that the protocol only reads

The test can change a get-only property through its controller:

```swift
let session = SessionMock()
let user = MockState(session).user(initial: "Ada")

user.value = "Grace"
#expect(session.user == "Grace")
```

<!-- separate example -->

## Make a property fail

For a getter that throws, the state is a `Result`:

```swift
let session = SessionMock()
let status = MockState(session).status(initial: .success("ready"))
#expect(try session.status == "ready")

status.fail(with: .unavailable)
#expect(throws: SyncError.unavailable) { try session.status }
```

## Good to know

- An assignment changes the state first, and then runs a matching `Perform` action.
- A newer `MockState` replaces an older one for the same property.
- For a static property, pass the mock type: `MockState(ServiceMock.self)`.
- `resetMock` with `.invocations` keeps the value. With `.stubs`, reading the property no longer returns it. With `.actions`, assignments no longer change it.
- Properties with [noncopyable types](/docs/mocksmith-swift/documentation/noncopyable-types/) have no state, because the mock can't keep their value.
