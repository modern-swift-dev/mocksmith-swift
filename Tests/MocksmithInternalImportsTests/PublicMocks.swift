public import ExternalChildProtocols
import Mocksmith

// This target enables `InternalImportsByDefault` and treats warnings as errors, so a generated file
// with a missing, duplicated, or unused public import does not compile. This file imports Mocksmith
// without `public`; the generated mocks still need it.

@Mockable public protocol PublicDirectService {
    func value(_ input: Int) -> Int
}

@Mockable public protocol PublicInheritedService: ExternalSchedule {
    func value(_ input: Int) -> Int
}

@Mockable package protocol PackageInheritedService: ExternalSchedule {}
