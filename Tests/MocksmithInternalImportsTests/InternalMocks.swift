public import Foundation
public import Mocksmith

/// Only this declaration needs the public imports; the internal mock does not.
public func dailyCalls(since date: Date) -> Count {
    .atLeast(max(1, Int(Date().timeIntervalSince(date) / 86400)))
}

@Mockable protocol InternalService {
    func date(_ input: Int) -> Date
}
