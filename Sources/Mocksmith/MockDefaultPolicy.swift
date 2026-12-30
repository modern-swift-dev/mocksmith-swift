/// Controls the values returned by unstubbed, nonthrowing instance requirements.
///
/// The real result type decides, so a type alias or associated type that stands for `Void` or an optional
/// is treated like the type itself.
public enum MockDefaultPolicy: Sendable {
    /// Every unstubbed call to a nonthrowing requirement is a precondition failure. This is the
    /// default.
    case strict
    /// Unstubbed nonthrowing requirements that return `Void`, including property and subscript setters,
    /// do nothing. Other results still need a stub.
    case void
    /// Like ``void``, and unstubbed nonthrowing requirements that return an optional return `nil`.
    case voidAndOptional
}
