public import ExternalChildProtocols
public import Foundation
import Mocksmith

// The declarations here need these public imports, but the mocks do not, because their
// requirements only use types of Swift and of this target.

public struct PublicValue: Equatable {
    public let date: Date
}

@Mockable public protocol OwnTypesService {
    func value(_ input: PublicStep) -> PublicStep?
}

@Mockable public protocol StandardTypesService: ExternalNamedProtocol {
    func value(_ input: Int) throws -> [String: Int]
}
