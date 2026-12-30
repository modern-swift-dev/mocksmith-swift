#if canImport(ObjectiveC)
    import Mocksmith
    import MocksmithXCTest
    import XCTest

    /// A test case whose tests fail on purpose. XCTest finds no tests in it; the class below runs them.
    final class FailingRequirementProbe: XCTestCase {
        static let lastArgumentLine: Int = #line + 7
        static let onlyArgumentLine: Int = #line + 10
        private(set) var issues: [XCTIssue] = []

        private let history = MockMember<Int, Void, Void>(name: "save(_:)").callHistory { _ in true }

        @objc func requireLastArgument() throws {
            _ = try history.requireLastArgument()
        }

        @objc func requireOnlyArgument() throws {
            _ = try history.requireOnlyArgument()
        }

        override static var defaultTestSuite: XCTestSuite {
            XCTestSuite(name: "FailingRequirementProbe")
        }

        override func record(_ issue: XCTIssue) {
            issues.append(issue)
        }
    }

    final class XCTestRequirementFailureTests: XCTestCase {
        func testFailedLastArgumentRequirementIsOneFailureAtTheCaller() {
            assertOneFailure(
                of: #selector(FailingRequirementProbe.requireLastArgument),
                message: "Expected at least one matching call to save(_:).",
                line: FailingRequirementProbe.lastArgumentLine
            )
        }

        func testFailedOnlyArgumentRequirementIsOneFailureAtTheCaller() {
            assertOneFailure(
                of: #selector(FailingRequirementProbe.requireOnlyArgument),
                message: "Expected exactly one matching call to save(_:); received 0.",
                line: FailingRequirementProbe.onlyArgumentLine
            )
        }

        private func assertOneFailure(of selector: Selector, message: String, line: Int) {
            let probe = FailingRequirementProbe(selector: selector)
            probe.run()

            XCTAssertEqual(probe.issues.map { $0.compactDescription.contains(message) }, [true])
            XCTAssertEqual(probe.issues.map(\.sourceCodeContext.location?.lineNumber), [line])
            XCTAssertEqual(probe.issues.map(\.sourceCodeContext.location?.fileURL.lastPathComponent), ["XCTestRequirementFailureTests.swift"])
        }
    }
#endif
