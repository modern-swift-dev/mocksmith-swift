/// Names of types that every file sees without an import, and the attributes that
/// the generator handles itself. Other names that no readable source declares could
/// come from any import, so the list only has to cover what signatures often use.
let swiftTypeNames: Set<String> = [
    "Actor", "Any", "AnyActor", "AnyClass", "AnyHashable", "AnyIterator", "AnyKeyPath", "AnyObject", "AnySequence", "Array", "ArraySlice",
    "AsyncIteratorProtocol", "AsyncSequence", "AsyncStream", "AsyncThrowingStream", "BidirectionalCollection", "BinaryFloatingPoint",
    "BinaryInteger", "BitwiseCopyable", "Bool", "CaseIterable", "Character", "Clock", "ClosedRange", "Codable", "CodingKey", "Collection",
    "Comparable", "ContiguousArray", "ContinuousClock", "Copyable", "CustomDebugStringConvertible", "CustomStringConvertible", "Decodable",
    "Decoder", "Dictionary", "Double", "Duration", "Encodable", "Encoder", "Equatable", "Error", "Escapable", "Executor",
    "FixedWidthInteger", "Float", "FloatingPoint", "Hashable", "Hasher", "Identifiable", "InstantProtocol", "Int", "Int128", "Int16",
    "Int32", "Int64", "Int8", "IteratorProtocol", "KeyPath", "KeyValuePairs", "LosslessStringConvertible", "MainActor", "MockNoncopyable",
    "Mockable", "Mocksmith", "MutableCollection", "Never", "Numeric", "ObjectIdentifier", "Optional", "PartialKeyPath",
    "RandomAccessCollection", "RandomNumberGenerator", "Range", "RangeReplaceableCollection", "RawRepresentable", "ReferenceWritableKeyPath",
    "Result", "Sendable", "SendableMetatype", "Sequence", "Set", "SetAlgebra", "SignedInteger", "SignedNumeric", "StaticString",
    "Strideable", "String", "StringProtocol", "Substring", "SuspendingClock", "Swift", "SystemRandomNumberGenerator", "Task",
    "TaskPriority", "UInt", "UInt128", "UInt16", "UInt32", "UInt64", "UInt8", "UnicodeScalar", "UnownedSerialExecutor",
    "UnsafeMutableRawPointer", "UnsafePointer", "UnsafeRawPointer", "UnsignedInteger", "Void", "WritableKeyPath"
]
