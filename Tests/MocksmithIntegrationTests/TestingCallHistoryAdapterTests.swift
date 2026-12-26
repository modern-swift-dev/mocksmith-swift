import Mocksmith
import MocksmithTesting
import Testing

@MainActor
@Mockable(.macro) private protocol AdapterPendingService {
    func load() async -> Int
}

@Test private func `swift testing call assertions succeed`() async throws {
    let member = MockMember<Int, Void, Void>(name: "save(_:)")
    let history = member.callHistory { _ in true }
    member.record(1)

    await history.expectCount(1, timeout: .seconds(1))
    #expect(try history.requireOnlyArgument() == 1)
    #expect(try history.requireLastArgument() == 1)
}

@Test @MainActor private func `swift testing pending assertion succeeds`() async {
    let mock = AdapterPendingServiceMock()
    let pending = Given(mock).load().willSuspend().control
    let invocation = Task { await mock.load() }

    await pending.expectCalled(timeout: .seconds(1))
    pending.resume(returning: 42)
    #expect(await invocation.value == 42)
}

@Test private func `swift testing wait assertion reports timeout at caller`() async {
    let member = MockMember<Int, Void, Void>(name: "save(_:)")
    let history = member.callHistory { _ in true }
    let location = SourceLocation(fileID: #fileID, filePath: #filePath, line: 5252, column: 4)

    await withKnownIssue {
        await history.expectCount(1, timeout: .milliseconds(1), sourceLocation: location)
    } matching: { issue in
        issue.sourceLocation == location
            && issue.comments.contains(Comment(rawValue: "Timed out waiting for 1 call(s) to save(_:); received 0."))
    }
}

@Test private func `swift testing wait assertion reports cancellation at caller`() async {
    let member = MockMember<Int, Void, Void>(name: "save(_:)")
    let history = member.callHistory { _ in true }
    let location = SourceLocation(fileID: #fileID, filePath: #filePath, line: 5255, column: 6)

    await withKnownIssue {
        let waiting = Task {
            await history.expectCount(1, timeout: .seconds(1), sourceLocation: location)
        }
        waiting.cancel()
        await waiting.value
    } matching: { issue in
        issue.sourceLocation == location
            && issue.comments.contains(Comment(rawValue: "Waiting for mock calls was cancelled."))
    }
}

@Test private func `swift testing requirement reports empty history at caller`() {
    let member = MockMember<Int, Void, Void>(name: "save(_:)")
    let history = member.callHistory { _ in true }
    let location = SourceLocation(fileID: #fileID, filePath: #filePath, line: 5253, column: 5)

    withKnownIssue {
        #expect(throws: CallHistoryError.expectedAtLeastOne(member: "save(_:)")) {
            try history.requireLastArgument(sourceLocation: location)
        }
    } matching: { issue in
        issue.sourceLocation == location
            && issue.comments.contains(Comment(rawValue: "Expected at least one matching call to save(_:)."))
    }
}

private func isAtCaller(_ issue: Issue, line: Int) -> Bool {
    issue.sourceLocation?.fileID == #fileID && issue.sourceLocation?.line == line
}

@Test private func `swift testing call history helpers default to caller location`() async {
    let member = MockMember<Int, Void, Void>(name: "save(_:)")
    let history = member.callHistory { _ in true }

    let waitLine = #line + 2
    await withKnownIssue {
        await history.expectCount(1, timeout: .milliseconds(1))
    } matching: { isAtCaller($0, line: waitLine) }

    let onlyLine = #line + 2
    withKnownIssue {
        _ = try? history.requireOnlyArgument()
    } matching: { isAtCaller($0, line: onlyLine) }

    let lastLine = #line + 2
    withKnownIssue {
        _ = try? history.requireLastArgument()
    } matching: { isAtCaller($0, line: lastLine) }
}

@Test @MainActor private func `swift testing pending helper defaults to caller location`() async {
    let mock = AdapterPendingServiceMock()
    let pending = Given(mock).load().willSuspend().control

    let line = #line + 2
    await withKnownIssue {
        await pending.expectCalled(timeout: .milliseconds(1))
    } matching: { isAtCaller($0, line: line) }
}
