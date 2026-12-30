package import ExternalChildProtocols
import Mocksmith

/// Without a public mock in the file, a public import would be unused.
@Mockable package protocol PackageOnlyService: ExternalSchedule {
    func value(_ input: Int) -> Int
}
