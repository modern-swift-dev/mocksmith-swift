---
title: "Stubbing methods"
description: "Every will… and then… method, and the requirements that have it."
group: Reference
order: 1
---

# Stubbing methods

`Given` offers these methods for functions, property getters, and subscript getters. A `will…` method sets the first outcomes, and a `then…` method adds more. The API reference does not list them, because which ones exist depends on your protocol. "Noncopyable" means a member that uses [noncopyable types](/docs/mocksmith-swift/documentation/noncopyable-types/).

| Methods | Outcome | Available for |
| --- | --- | --- |
| `willReturn`, `thenReturn` | Returns the values in order. | Members that return a value and `async` `Void` members, except noncopyable ones. |
| `willSucceed`, `thenSucceed` | Returns normally. | `Void` members that are throwing, or `async` and not noncopyable. |
| `willThrow`, `thenThrow` | Throws the errors in order. | Members with `throws`, with or without an error type. |
| `willResolve`, `thenResolve` | Returns or throws each `Result` in order. | Throwing members, except noncopyable ones. |
| `willProduce`, `thenProduce` | Calls each closure for a new result. | Noncopyable members that return a value. |
| `willAnswer`, `thenAnswer` | Computes the outcome from the arguments of the call. | Members with any method above, except `rethrows` members, parameter packs, and synchronous throwing `Void` subscripts. |
| `willSuspend`, `thenSuspend` | Keeps the call waiting until you resume it. | `async` members, except noncopyable and `rethrows` ones. |
| `willPublish` | Returns a publisher that you control. It has no `then…` form. | Synchronous members that don't throw and return `AnyPublisher`, with [MocksmithCombine](/docs/mocksmith-swift/documentation/combine-publishers/). |

## Members without stubbing methods

Setters have none of these methods. Neither do `Void` members that are:

- synchronous and don't throw;
- `rethrows`;
- noncopyable and don't throw.

`Given` alone lets these calls succeed. Use [`Perform`](/docs/mocksmith-swift/documentation/running-callbacks/) to run code for them.

`Void` here means a result that is written as `Void` or `()`, or left out. Stub a type alias of `Void` as a value, with `willReturn(())`.
