import Mocksmith

// These types hide Mocksmith's and Swift's own types of the same names in every file
// of this module, including the generated ones.

struct Count: Equatable { var value = 0 }
struct Parameter: Equatable { var value = 0 }
struct CallHistory {}
struct InOrder {}
struct InOrderMock {}
struct GenericMockRegistry {}
struct MockDefaultPolicy {}
struct Mock {}
struct MockMember {}
struct MockPropertyState {}
struct MockScope {}
struct StaticMock {}
struct StaticMockRegistry {}
struct TransientMockMember {}
struct VerificationResult {}
struct Mocksmith {}

struct ObjectIdentifier {}
struct Result: Equatable { var value = 0 }

enum Error: Swift.Error, Equatable { case failed }

func preconditionFailure(_ message: Int) {}
func withoutActuallyEscaping(_ value: Int) {}
