import Foundation

/// Selects how a protocol's mock is generated.
public enum MockGeneration {
    /// Uses compiler macro expansion for direct protocols.
    /// Protocols with custom inheritance still require the build plugin.
    case macro

    /// Generates Swift source with `MocksmithBuildPlugin` before compilation.
    /// Attach the plugin to the target that declares the protocol. The protocol
    /// must be unconditional, top-level, and internal, package, or public, with
    /// requirement types accessible from the generated source file.
    case buildPlugin
}

/// Generates a strict mock for a protocol.
/// The default requires `MocksmithBuildPlugin` on the declaring target.
/// Use `.macro` for private, fileprivate, nested, or conditional direct protocols.
@attached(peer, names: suffixed(Mock))
public macro Mockable(_ generation: MockGeneration = .buildPlugin) = #externalMacro(module: "MocksmithMacros", type: "MockableMacro")

/// Implementation detail used by `MocksmithBuildPlugin`.
public enum _MocksmithAccess {
    case `internal`
    case package
    case `public`
}

/// Marks a requirement whose named argument or result types are noncopyable.
/// Generated mocks use a transient, count-only channel for the requirement.
@attached(peer, names: arbitrary)
public macro MockNoncopyable() = #externalMacro(module: "MocksmithMacros", type: "MockNoncopyableMacro")

/// Returns the selectors that stub the members of `mock`.
///
/// Selectors take ``Parameter`` matchers. When several stubs match a call, the most specific one wins,
/// then the newest.
public func Given<M: Mock>(_ mock: M) -> M.Given {
    mock.given()
}

/// Returns the selectors that stub the static members of the mock type `type`.
///
/// Static stubs are shared by the whole process. Use ``withIsolatedStaticMocks(isolation:_:)`` to keep
/// parallel tests apart.
public func Given<M: StaticMock>(_ type: M.Type) -> M.StaticGiven {
    type.given()
}

/// Returns the selectors that read the recorded calls of `mock` as ``CallHistory`` values. Reading
/// history neither marks calls as verified nor captures arguments. Noncopyable requirements have no
/// history selector.
public func Calls<M: _MocksmithCallInspectable>(_ mock: M) -> M.Calls {
    mock._mocksmithCalls()
}

/// Returns the selectors that read the recorded static calls of the mock type `type`.
public func Calls<M: _MocksmithStaticCallInspectable>(_ type: M.Type) -> M.StaticCalls {
    type._mocksmithStaticCalls()
}

/// Returns the selectors that control the properties of `mock`.
///
/// Each selector takes an initial value, or an initial `Result` for a throwing property, stubs the
/// getter, and returns a ``MockPropertyState``. For a settable property, assignments also update that
/// state, before any matching `Perform` action runs.
public func MockState<M: _MocksmithStateControllable>(_ mock: M) -> M.MockState {
    mock._mocksmithState()
}

/// Returns the selectors that control the static properties of the mock type `type`, each through a
/// ``MockPropertyState``.
public func MockState<M: _MocksmithStaticStateControllable>(_ type: M.Type) -> M.StaticMockState {
    type._mocksmithStaticState()
}

/// Returns the selectors that add actions to the members of `mock`. An action runs on each matching
/// call, where the requirement itself runs: on the mock's actor for an actor-isolated requirement, even
/// an async one. It also makes a `Void` member succeed. A member that returns a value still needs a stub.
public func Perform<M: Mock>(_ mock: M) -> M.Perform {
    mock.perform()
}

/// Returns the selectors that add actions to the static members of the mock type `type`.
public func Perform<M: StaticMock>(_ type: M.Type) -> M.StaticPerform {
    type.perform()
}

/// Clears the state selected by `scopes` for every member of `mock`. The default is everything; an
/// empty array clears nothing.
public func resetMock(_ mock: some Mock, scopes: [MockScope] = Array(MockScope.all)) {
    for scope in scopes {
        mock.resetMock(scope)
    }
}

/// Clears the state selected by `scopes` for every static member of the mock type `type`, in the
/// current static mock registry. The default is everything; an empty array clears nothing.
public func resetMock(_ type: (some StaticMock).Type, scopes: [MockScope] = Array(MockScope.all)) {
    for scope in scopes {
        type.resetMock(scope)
    }
}
