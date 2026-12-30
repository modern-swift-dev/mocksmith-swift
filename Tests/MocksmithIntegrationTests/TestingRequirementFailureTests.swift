import Mocksmith
import MocksmithTesting
import Synchronization
import Testing

/// Runs a test body that fails in `require` and returns the message and line of every issue it reports.
private func issues(of body: () throws -> Void) throws -> [String] {
    let reported = Mutex<[String]>([])
    try withKnownIssue {
        try body()
    } matching: { issue in
        let line = issue.sourceLocation.map { "\($0.line)" } ?? "unknown"
        reported.withLock { $0.append("\(line): \(issue.comments.map(\.rawValue).joined(separator: " "))") }
        return true
    }
    return reported.withLock { $0 }
}

@Test private func `a failed last argument requirement is one issue at the caller`() throws {
    let history = MockMember<Int, Void, Void>(name: "save(_:)").callHistory { _ in true }

    let line = #line + 1
    let reported = try issues { _ = try history.requireLastArgument() }

    #expect(reported == ["\(line): Expected at least one matching call to save(_:)."])
}

@Test private func `a failed only argument requirement is one issue at the caller`() throws {
    let member = MockMember<Int, Void, Void>(name: "save(_:)")
    member.record(1)
    member.record(2)
    let history = member.callHistory { _ in true }

    let line = #line + 1
    let reported = try issues { _ = try history.requireOnlyArgument() }

    #expect(reported == ["\(line): Expected exactly one matching call to save(_:); received 2."])
}
