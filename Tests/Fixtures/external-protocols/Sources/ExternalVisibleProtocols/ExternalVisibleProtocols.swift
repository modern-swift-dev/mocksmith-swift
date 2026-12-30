public protocol ExternalOverlapping {
    func visible() -> Int
}

public protocol ExternalScoped {
    func scoped() -> Int
}

public protocol ExternalFileShadowed {
    func imported() -> Int
}

/// Shares its name with the protocol of Swift's concurrency library.
public protocol Actor {
    func act() -> Int
}
