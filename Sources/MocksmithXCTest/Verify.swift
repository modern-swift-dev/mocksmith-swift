@_exported public import Mocksmith
import XCTest

/// Returns selectors that check the recorded calls of `mock`.
///
/// Calling a selector checks at once and reports an XCTest failure when the number of matching calls
/// does not satisfy `count`. `Verify(mock)` without a selector checks nothing.
///
/// - Parameters:
///   - mock: The mock to check.
///   - count: The required number of matching calls. The default is at least one.
///   - file: The file where a failure is reported.
///   - line: The line where a failure is reported.
public func Verify<M: Mock>(
    _ mock: M,
    _ count: Count = .atLeast(1),
    file: StaticString = #filePath,
    line: UInt = #line
) -> M.Verify {
    mock.verification(count: count) {
        report($0, file: file, line: line)
    }
}

/// Returns selectors that require exactly `count` matching calls on `mock`, reporting an XCTest
/// failure otherwise. A negative `count` is a precondition failure.
public func Verify<M: Mock>(
    _ mock: M,
    _ count: Int,
    file: StaticString = #filePath,
    line: UInt = #line
) -> M.Verify {
    Verify(mock, .exactly(count), file: file, line: line)
}

/// Returns selectors that check the recorded static calls of the mock type `mock`. Calling a
/// selector reports an XCTest failure when the number of matching calls does not satisfy `count`,
/// which defaults to at least one.
public func Verify<M: StaticMock>(
    _ mock: M.Type,
    _ count: Count = .atLeast(1),
    file: StaticString = #filePath,
    line: UInt = #line
) -> M.StaticVerify {
    M.verification(count: count) {
        report($0, file: file, line: line)
    }
}

/// Returns selectors that require exactly `count` matching static calls on the mock type `mock`,
/// reporting an XCTest failure otherwise.
public func Verify<M: StaticMock>(
    _ mock: M.Type,
    _ count: Int,
    file: StaticString = #filePath,
    line: UInt = #line
) -> M.StaticVerify {
    Verify(mock, .exactly(count), file: file, line: line)
}

/// Checks that calls happened in a given order, reporting one XCTest failure if they did not.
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
///   - file: The file where a failure is reported.
///   - line: The line where a failure is reported.
///   - body: Adds the expected calls. It runs immediately. Adding none is a failure.
public func VerifyInOrder(
    _ mode: InOrderMode = .strict,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ body: (InOrder) -> Void
) {
    let order = InOrder(mode: mode)
    body(order)
    report(order.verification(), file: file, line: line)
}

/// Reports an XCTest failure if `mock` has calls that no successful `Verify` or `VerifyInOrder`
/// covered. Reading `Calls` does not cover a call. The message lists each member and its number of
/// unverified calls.
public func VerifyNoMoreInteractions(
    _ mock: some _MocksmithExhaustiveMock,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    report(_mocksmithNoMoreInteractionsResult(mock._mocksmithUnverifiedInvocations), file: file, line: line)
}

/// Reports an XCTest failure if the mock type `mock` has static calls that no successful `Verify`
/// or `VerifyInOrder` covered.
public func VerifyNoMoreInteractions<M: _MocksmithExhaustiveStaticMock>(
    _ mock: M.Type,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    report(_mocksmithNoMoreInteractionsResult(M._mocksmithUnverifiedInvocations), file: file, line: line)
}

public extension CallHistory {
    /// Waits for matching calls and reports a test failure if the wait fails.
    /// The guarantees and limits are those of `waitForCount(_:timeout:)`.
    func expectCount(
        _ count: Int,
        timeout: Duration,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await waitForCount(count, timeout: timeout)
        } catch {
            XCTFail(mocksmithAdapterMessage(for: error), file: file, line: line)
        }
    }

    /// Returns the sole matching argument. Otherwise it reports one test failure at `file` and `line` and
    /// throws the error `XCTUnwrap` throws, which XCTest does not report again.
    func requireOnlyArgument(
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> Arguments {
        do {
            return try onlyArgument
        } catch let error as CallHistoryError {
            let onlyMatch: Arguments? = nil
            return try XCTUnwrap(onlyMatch, mocksmithAdapterMessage(for: error), file: file, line: line)
        }
    }

    /// Returns the last matching argument. If none exists, it reports one test failure at `file` and `line`
    /// and throws the error `XCTUnwrap` throws, which XCTest does not report again.
    func requireLastArgument(
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> Arguments {
        let error = CallHistoryError.expectedAtLeastOne(member: _mocksmithMemberName)
        return try XCTUnwrap(lastArgument, mocksmithAdapterMessage(for: error), file: file, line: line)
    }
}

public extension PendingCall {
    /// Waits for pending invocations and reports a test failure if the wait fails.
    func expectCalled(
        count: Int = 1,
        timeout: Duration,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await waitUntilCalled(count: count, timeout: timeout)
        } catch {
            XCTFail(mocksmithAdapterMessage(for: error), file: file, line: line)
        }
    }
}

private func report(_ result: VerificationResult, file: StaticString, line: UInt) {
    guard !result.success else {
        return
    }
    XCTFail(result.message, file: file, line: line)
}
