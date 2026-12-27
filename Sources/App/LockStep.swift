extension AssistStepper {
    /// Opens the write of one level of a lock or cap code, if no other is open and the last one is over for long enough.
    /// Call `finished` when it is over, as for every other step.
    ///
    /// `step` refuses +4 for 5 s after level 0, because 0 to +4 locks the bike. For the lock code that is what is wanted,
    /// and for the others LockCode waits itself. So for +4 this asks for the step down from the same level: that opens the
    /// same write by the same rules, and the moment at level 0 stays known for the level control.
    mutating func open(level: Int, from current: Int, now: Double) -> Bool {
        guard (0...4).contains(level), abs(level - current) == 1 else { return false }
        if case .send = step(from: current, up: level > current && level < 4, now: now) { return true }
        return false
    }
}
