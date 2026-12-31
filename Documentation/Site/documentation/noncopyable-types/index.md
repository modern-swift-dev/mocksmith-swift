---
title: "Mock noncopyable types"
description: "Stub and verify requirements that take or return values that can't be copied."
group: Guides
order: 10
---

# Mock noncopyable types

A mock can't keep a noncopyable value, neither to return it later nor to compare it after the call. Such requirements have their own rules: you produce a new value for each call, and you verify only the number of calls.

Mark each requirement that names a noncopyable type with `@MockNoncopyable`. One that spells out `~Copyable` does not need it.

```swift
import Mocksmith
import MocksmithTesting
import Testing

struct Token: ~Copyable {
    let raw: Int
}

@Mockable
protocol TokenService: ~Copyable {
    @MockNoncopyable
    func make() -> Token

    @MockNoncopyable
    func inspect(_ token: borrowing Token) -> Int
}
```

```swift
let service = TokenServiceMock()
Given(service).make().willProduce { Token(raw: 7) }
Given(service).inspect(.matching { $0.raw == 7 }).willProduce { 1 }

let token = service.make()
#expect(service.inspect(token) == 1)

Verify(service, 1).inspect()
```

- `willProduce` takes one or more closures. They run in order, and the last one repeats.
- `.any` and `.matching` choose the stub. `.value` and captors need values that can be copied.
- `Perform` and `willAnswer` borrow the arguments while the call runs.
- `Verify` takes no matchers, because the arguments are gone.

## Tell overloads apart

In `Verify`, pass `()` for each label when overloads differ in their labels. Use `returning:` when they differ in their result:

<!-- separate example -->

```swift
@Mockable
protocol Vault: ~Copyable {
    @MockNoncopyable init(token: consuming Token)
    @MockNoncopyable func open(first token: borrowing Token)
    @MockNoncopyable func open(second token: borrowing Token)
    @MockNoncopyable func issue() -> Token
    @MockNoncopyable func issue() -> Int
}
```

```swift
let vault = VaultMock(token: Token(raw: 1))
Given(vault).open(first: .any)
Given(vault).issue(returning: Int.self).willProduce { 3 }

vault.open(first: Token(raw: 2))
let number: Int = vault.issue()

#expect(number == 3)
Verify(vault, 1).open(first: ())
Verify(vault, .never).issue(returning: Token.self)
```

Overloads that differ only in the types of their arguments are an error, because a count can't tell them apart.

## Limits

- A generic member, or one with a `some` parameter, can have only one argument. Put several into one named wrapper type.
- A `borrowing` parameter can't be combined with other parameters. Use a wrapper type here too, or remove `borrowing` if the type can be copied.
- Parameter packs, closures that don't escape, `willSuspend`, and `MockState` are not available.
- A protocol [can't have](/docs/mocksmith-swift/documentation/supported-syntax/#not-supported) noncopyable associated types.
