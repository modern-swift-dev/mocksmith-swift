---
title: "Mock inherited protocols"
description: "Mock a protocol that inherits requirements, from the same package or another one."
group: Guides
order: 9
---

# Mock inherited protocols

Put `@Mockable` on the child protocol. The plugin finds the requirements of its parents and adds them to the mock:

```swift
import Mocksmith
import MocksmithTesting
import Testing

protocol Readable {
    func read(_ id: Int) -> String
}

@Mockable
protocol Store: Readable {
    func count() -> Int
}
```

```swift
let store = StoreMock()
Given(store).read(.value(1)).willReturn("one")
Given(store).count().willReturn(1)

#expect(store.read(1) == "one")
#expect(store.count() == 1)
```

`protocol Store where Self: Readable` works in the same way.

<!-- separate example -->

## Mock a composition

`@Mockable` can't go on a type alias. Declare a protocol that inherits from it:

```swift
protocol Named {
    func name() -> String
}

typealias NamedStore = Readable & Named

@Mockable
protocol CombinedStore: NamedStore {}
```

## Parents from another package

A parent in another package works without more setup if the protocol is `public` and the package is a source dependency of your target. The plugin can't read a parent from the SDK, a binary framework, or a precompiled module, or one that another plugin or macro generates.

In an Xcode project, [the rules are different](/docs/mocksmith-swift/documentation/xcode-projects/).

## Where the child can be

The child needs [what the plugin needs](/docs/mocksmith-swift/documentation/how-mocks-are-generated/#what-the-plugin-needs). `@Mockable(.macro)` is no way around it, because it can't read parents.

If a parent's file imports a module inside `#if`, the plugin uses the compiler flags of the child's target. If only the parent's target sets the flag, import that module in the child's file too.

## When several protocols state the same requirement

- The mock has one member for it. It is synchronous, nonthrowing, or nonfailable if any of the declarations is.
- A child can fix an associated type of its parent with `where Entity == User`, a type alias, or a requirement with a concrete type. The mock then has no generic parameter for it.
- A child can state a method again with a concrete result, such as `func load() -> Int` for the inherited `func load() -> Value`. If two methods could do so, the plugin can't choose and keeps all of them as overloads. Say what `Value` is with a `where` clause.

## When a type name is ambiguous

A type means what it means in the file of its requirement, and the mock adds the module name where it has to. The plugin can't do that for a module without source code, and reports an error. Then write the module name in the requirement yourself. Do the same if the generated mock says that a type is ambiguous.

The plugin sees through type aliases when it compares requirements, except for aliases that are nested in a type or that come from a module without source code. Spell those in the same way in every declaration.
