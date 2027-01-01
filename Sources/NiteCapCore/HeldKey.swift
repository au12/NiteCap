/// Which shortcut is being held. Fingers overlap: F5 often goes down before F6 is up, and letting go of F6 then
/// must not stop F5.
public struct HeldKey: Sendable {
    public private(set) var id: UInt32?
    public init() {}
    public mutating func press(_ id: UInt32) { self.id = id }
    /// True when this was the key being held, so repeating should stop.
    public mutating func release(_ id: UInt32) -> Bool {
        guard self.id == id else { return false }
        self.id = nil
        return true
    }
}
