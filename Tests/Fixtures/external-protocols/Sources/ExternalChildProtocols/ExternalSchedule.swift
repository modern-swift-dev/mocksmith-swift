import Foundation

public struct ExternalAppointment: Equatable {
    public let date: Date

    public init(date: Date) {
        self.date = date
    }
}

/// Its requirement uses a type from a module that this file imports without an access level.
public protocol ExternalSchedule {
    func next(after date: Date) -> ExternalAppointment
}
