#if canImport(ObjectiveC)
    import Mocksmith
    import MocksmithXCTest
    import XCTest

    /// Each test ends by throwing the requirement's error, which XCTest must not report a second time.
    final class XCTestRequirementFailureTests: XCTestCase {
        private let history = MockMember<Int, Void, Void>(name: "save(_:)").callHistory { _ in true }

        func testFailedLastArgumentRequirementIsOneFailureAtTheCaller() throws {
            expectOneFailure("Expected at least one matching call to save(_:).", line: #line + 1)
            _ = try history.requireLastArgument()
        }

        func testFailedOnlyArgumentRequirementIsOneFailureAtTheCaller() throws {
            expectOneFailure("Expected exactly one matching call to save(_:); received 0.", line: #line + 1)
            _ = try history.requireOnlyArgument()
        }

        /// Expects a single failure in the rest of the test. Any other failure, or a second one, fails the test.
        private func expectOneFailure(_ message: String, line: Int) {
            var isReported = false
            let options = XCTExpectedFailure.Options()
            options.issueMatcher = { issue in
                let location = issue.sourceCodeContext.location
                let isExpected = !isReported && issue.compactDescription.contains(message)
                    && location?.lineNumber == line
                    && location?.fileURL.lastPathComponent == "XCTestRequirementFailureTests.swift"
                isReported = isReported || isExpected
                return isExpected
            }
            XCTExpectFailure("The failed requirement is intentional", options: options)
        }
    }
#endif
