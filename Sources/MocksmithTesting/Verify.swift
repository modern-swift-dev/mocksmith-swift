@_exported public import Mocksmith
@_exported public import Testing

/// Returns selectors that check the recorded calls of `mock`.
///
/// Calling a selector checks at once and records a Swift Testing issue when the number of matching
/// calls does not satisfy `count`. `Verify(mock)` without a selector checks nothing.
///
/// - Parameters:
///   - mock: The mock to check.
///   - count: The required number of matching calls. The default is at least one.
///   - sourceLocation: Where a failure is reported.
public func Verify<M: Mock>(
    _ mock: M,
    _ count: Count = .atLeast(1),
    sourceLocation: SourceLocation = #_sourceLocation
) -> M.Verify {
    mock.verification(count: count) {
        record($0, sourceLocation: sourceLocation)
    }
}

/// Returns selectors that require exactly `count` matching calls on `mock`, recording a Swift
/// Testing issue otherwise. A negative `count` is a precondition failure.
public func Verify<M: Mock>(
    _ mock: M,
    _ count: Int,
    sourceLocation: SourceLocation = #_sourceLocation
) -> M.Verify {
    Verify(mock, .exactly(count), sourceLocation: sourceLocation)
}

/// Returns selectors that check the recorded static calls of the mock type `mock`. Calling a
/// selector records a Swift Testing issue when the number of matching calls does not satisfy `count`,
/// which defaults to at least one.
public func Verify<M: StaticMock>(
    _ mock: M.Type,
    _ count: Count = .atLeast(1),
    sourceLocation: SourceLocation = #_sourceLocation
) -> M.StaticVerify {
    M.verification(count: count) {
        record($0, sourceLocation: sourceLocation)
    }
}

/// Returns selectors that require exactly `count` matching static calls on the mock type `mock`,
/// recording a Swift Testing issue otherwise.
public func Verify<M: StaticMock>(
    _ mock: M.Type,
    _ count: Int,
    sourceLocation: SourceLocation = #_sourceLocation
) -> M.StaticVerify {
    Verify(mock, .exactly(count), sourceLocation: sourceLocation)
}

/// Checks that calls happened in a given order, recording one Swift Testing issue if they did not.
///
/// ```swift
/// VerifyInOrder { order in
///     order.expect(cache).read()
///     order.expect(api).fetch()
/// }
/// ```
///
/// - Parameters:
///   - mode: Whether other calls may come between the expected ones.
///   - sourceLocation: Where a failure is reported.
///   - body: Adds the expected calls. It runs immediately. Adding none is a failure.
public func VerifyInOrder(
    _ mode: InOrderMode = .strict,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ body: (InOrder) -> Void
) {
    let order = InOrder(mode: mode)
    body(order)
    record(order.verification(), sourceLocation: sourceLocation)
}

/// Records a Swift Testing issue if `mock` has calls that no successful `Verify` or `VerifyInOrder`
/// covered. Reading `Calls` does not cover a call. The message lists each member and its number of
/// unverified calls.
public func VerifyNoMoreInteractions(
    _ mock: some _MocksmithExhaustiveMock,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    record(_mocksmithNoMoreInteractionsResult(mock._mocksmithUnverifiedInvocations), sourceLocation: sourceLocation)
}

/// Records a Swift Testing issue if the mock type `mock` has static calls that no successful
/// `Verify` or `VerifyInOrder` covered.
public func VerifyNoMoreInteractions<M: _MocksmithExhaustiveStaticMock>(
    _ mock: M.Type,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    record(_mocksmithNoMoreInteractionsResult(M._mocksmithUnverifiedInvocations), sourceLocation: sourceLocation)
}

public extension CallHistory {
    /// Waits for matching calls and records a test failure at `sourceLocation` if the wait fails.
    /// The guarantees and limits are those of `waitForCount(_:timeout:)`.
    func expectCount(
        _ count: Int,
        timeout: Duration,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        do {
            try await waitForCount(count, timeout: timeout)
        } catch {
            Issue.record(Comment(rawValue: mocksmithAdapterMessage(for: error)), sourceLocation: sourceLocation)
        }
    }

    /// Returns the sole matching argument. Otherwise it records one test failure at `sourceLocation` and
    /// throws the error `#require` throws, which Swift Testing does not report again.
    func requireOnlyArgument(
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> Arguments {
        do {
            return try onlyArgument
        } catch let error as CallHistoryError {
            let onlyMatch: Arguments? = nil
            return try #require(onlyMatch, Comment(rawValue: mocksmithAdapterMessage(for: error)), sourceLocation: sourceLocation)
        }
    }

    /// Returns the last matching argument. If none exists, it records one test failure at `sourceLocation`
    /// and throws the error `#require` throws, which Swift Testing does not report again.
    func requireLastArgument(
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> Arguments {
        let error = CallHistoryError.expectedAtLeastOne(member: _mocksmithMemberName)
        return try #require(lastArgument, Comment(rawValue: mocksmithAdapterMessage(for: error)), sourceLocation: sourceLocation)
    }
}

public extension PendingCall {
    /// Waits for pending invocations and records a test failure at `sourceLocation` if the wait fails.
    func expectCalled(
        count: Int = 1,
        timeout: Duration,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        do {
            try await waitUntilCalled(count: count, timeout: timeout)
        } catch {
            Issue.record(Comment(rawValue: mocksmithAdapterMessage(for: error)), sourceLocation: sourceLocation)
        }
    }
}

private func record(_ result: VerificationResult, sourceLocation: SourceLocation) {
    guard !result.success else {
        return
    }
    Issue.record(Comment(rawValue: result.message), sourceLocation: sourceLocation)
}
