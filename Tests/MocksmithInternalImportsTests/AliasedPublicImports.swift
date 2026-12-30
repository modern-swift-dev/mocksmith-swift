public import Foundation
import Mocksmith

public struct PublicStep: Equatable {
    public let index: Int
}

public typealias PublicStamp = Date

/// Its mock needs the public import, though only the alias names a type of Foundation.
@Mockable public protocol AliasedTypesService {
    func value(_ input: PublicStamp) -> Int
}
