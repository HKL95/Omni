import Foundation

/// Tells the person once when this installation was signed without the extra-memory permission.
@MainActor enum StrataMemoryNotice {
    private static let key = "StrataMemoryNoticeShown"
    /// The signature can't change while Omni runs. Games run inside Omni or in its guest process, so both need it.
    static let allowed: Bool = {
        guard let status = LCUtils.strataMemoryStatus() as? [String: Any] else { return true }
        return status["hostMemory"] as? Bool == true && status["guestMemory"] as? Bool == true
    }()
    static func due() -> Bool {
        let defaults = LCUtils.appGroupUserDefault
        // Allowed now: a later installation without it is worth a new notice.
        if allowed { defaults.removeObject(forKey: key); return false }
        guard !defaults.bool(forKey: key) else { return false }
        defaults.set(true, forKey: key)
        return true
    }
}
