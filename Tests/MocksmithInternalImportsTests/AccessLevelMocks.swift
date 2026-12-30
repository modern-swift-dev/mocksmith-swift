public import Mocksmith

public enum PublicNamespace {}

public extension PublicNamespace {
    @Mockable(.macro) protocol Service {
        var value: Int { get set }
        static func make(_ input: Int) -> Int
    }

    @Mockable(.macro) internal protocol InternalService {
        func value(_ input: Int) -> Int
    }
}

package extension PublicNamespace {
    @Mockable(.macro) protocol PackageService {
        func value(_ input: Int) -> Int
    }
}

@_spi(Testing) @Mockable public protocol SPIService {
    func value(_ input: Int) -> Int
}

@_spi(Testing) @Mockable(.macro) public protocol MacroSPIService {
    func value(_ input: Int) -> Int
}

@_spi(Testing) @Mockable public protocol InheritedSPIService: SPIService {}
