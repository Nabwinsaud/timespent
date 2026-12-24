/// Decides whether somebody is at the Mac. All times are seconds on the steady counter.
struct Attention {
    static let limit = 300.0

    /// The last moment somebody was known to be here. Away starts at this time.
    private(set) var lastActive: Double
    private(set) var isAway = false
    private var wasHidden = false

    init(now: Double) { lastActive = now }

    /// - Parameter hidden: screen locked or off, or another user is in front.
    mutating func update(now: Double, idle: Double, videoPlaying: Bool, hidden: Bool) {
        let lastInput = now - idle
        if hidden {
            if !isAway { lastActive = max(lastActive, lastInput) }
            isAway = true
        } else if isAway {
            // A video alone does not bring somebody back; input or unlocking does.
            if wasHidden || lastInput > lastActive + 1 {
                isAway = false
                lastActive = now
            }
        } else {
            lastActive = max(lastActive, videoPlaying ? now : lastInput)
            isAway = now - lastActive >= Self.limit
        }
        wasHidden = hidden
    }
}
