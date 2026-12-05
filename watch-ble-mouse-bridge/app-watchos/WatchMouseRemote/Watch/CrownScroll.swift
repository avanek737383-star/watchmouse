import Foundation

/// Converts the finite, continuous Crown range into relative mouse-wheel ticks.
struct CrownScroll {
    private var previous: Double = 0
    private var remainder: Double = 0

    mutating func reset(to value: Double) {
        previous = value.isFinite && (-1000...1000).contains(value) ? value : 0
        remainder = 0
    }

    mutating func ticks(for value: Double, reversed: Bool, speed: Double = 1) -> Int {
        guard value.isFinite, (-1000...1000).contains(value) else { return 0 }
        var delta = value - previous
        previous = value
        if delta > 1000 { delta -= 2000 }
        if delta < -1000 { delta += 2000 }
        // Discard old-direction fractional motion when the user reverses.
        // Otherwise it creates a dead zone before scrolling the other way.
        if delta * remainder < 0 { remainder = 0 }
        let gain = speed.isFinite ? min(64, max(0.5, speed)) : 1
        remainder += delta * gain
        let ticks = Int(remainder)
        remainder -= Double(ticks)
        return reversed ? -ticks : ticks
    }
}
