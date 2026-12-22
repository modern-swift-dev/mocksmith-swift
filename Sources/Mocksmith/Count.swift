import Foundation

/// Describes the number of matching invocations required for verification.
public struct Count: Sendable, ExpressibleByIntegerLiteral, Equatable, CustomStringConvertible {
    private enum Kind: Sendable, Equatable { case exactly(Int), atLeast(Int), atMost(Int), between(Int, Int) }
    private let kind: Kind

    /// Creates an exact count from an integer literal. A negative value is a precondition failure.
    public init(integerLiteral value: Int) {
        self = .exactly(value)
    }

    /// No matching calls. Equal to `exactly(0)`.
    public static var never: Count {
        .exactly(0)
    }

    /// Exactly `value` matching calls. A negative `value` is a precondition failure.
    public static func exactly(_ value: Int) -> Count {
        .init(kind: .exactly(value))
    }

    /// `value` or more matching calls, so `atLeast(0)` accepts any number. A negative `value` is a
    /// precondition failure.
    public static func atLeast(_ value: Int) -> Count {
        .init(kind: .atLeast(value))
    }

    /// At most `value` matching calls, including none. A negative `value` is a precondition failure.
    public static func atMost(_ value: Int) -> Count {
        .init(kind: .atMost(value))
    }

    /// From `lower` through `upper` matching calls, both included. A negative `lower`, or an `upper`
    /// below `lower`, is a precondition failure.
    public static func between(_ lower: Int, _ upper: Int) -> Count {
        .init(kind: .between(lower, upper))
    }

    /// A number of matching calls within `range`. A negative lower bound is a precondition failure.
    public static func between(_ range: ClosedRange<Int>) -> Count {
        .between(range.lowerBound, range.upperBound)
    }

    private init(kind: Kind) {
        switch kind {
            case let .exactly(value),
                 let .atLeast(value),
                 let .atMost(value):
                precondition(value >= 0, "Mock counts cannot be negative")
            case let .between(lower, upper):
                precondition(lower >= 0 && upper >= lower, "Mock count range is invalid")
        }
        self.kind = kind
    }

    /// Returns whether `value` matching calls satisfy this count.
    public func matches(_ value: Int) -> Bool {
        switch kind {
            case let .exactly(expected): value == expected
            case let .atLeast(minimum): value >= minimum
            case let .atMost(maximum): value <= maximum
            case let .between(lower, upper): (lower ... upper).contains(value)
        }
    }

    /// The count in words, such as `exactly 2 times` or `between 1 and 3 times`, as used in
    /// verification messages.
    public var description: String {
        switch kind {
            case let .exactly(value): "exactly \(value) times"
            case let .atLeast(value): "at least \(value) times"
            case let .atMost(value): "at most \(value) times"
            case let .between(lower, upper): "between \(lower) and \(upper) times"
        }
    }
}
