import Foundation

// Reserve readable rows and corner clearance before assigning space to charts.
struct DashboardLayout {
    let top: CGFloat
    let bottom: CGFloat
    let gap: CGFloat
    let header: CGFloat
    let tiles: CGFloat
    let footer: CGFloat
    let note: CGFloat
    let panels: CGFloat
    private let compact: Bool

    var footerSideInset: CGFloat { compact ? 6 : 4 }
    var balanceRows: Int { panels < 36 ? 1 : (panels < 42 ? 2 : (compact ? 3 : 4)) }

    static func callCost(_ dollars: Double?) -> String {
        guard let dollars, dollars.isFinite else { return "—" }
        return String(format: "$%.2f", dollars)
    }

    static func relativeChange(_ current: Double?, _ previous: Double?) -> String {
        guard let current, let previous, current.isFinite, previous.isFinite,
              current >= 0, previous >= 0 else { return "—" }
        let scale = max(current, previous)
        guard scale > 0 else { return "0%" }
        return signedChange((current - previous) / scale * 100, unit: "%")
    }

    static func rateChange(_ current: Double?, _ previous: Double?) -> String {
        guard let current, let previous, (0...1).contains(current), (0...1).contains(previous) else { return "—" }
        return signedChange((current - previous) * 100, unit: "pp")
    }

    private static func signedChange(_ value: Double, unit: String) -> String {
        if abs(value) < 0.05 { return "0" + unit }
        return (value > 0 ? "↑ " : "↓ ") + String(format: "%+.1f", value) + unit
    }

    static func latency(_ milliseconds: Double?) -> String {
        guard let milliseconds, milliseconds.isFinite, milliseconds >= 0 else { return "—" }
        if milliseconds <= 1_000 { return String(format: "%.0fms", milliseconds) }
        return (milliseconds / 1_000).formatted(.number.grouping(.never).precision(.fractionLength(0...2))) + "s"
    }

    static func abbreviated(_ value: Double, asCallCost: Bool = false) -> String? {
        guard value.isFinite, abs(value) >= 1_000 else { return nil }
        let units = ["K", "M", "B", "T"]
        var scaled = value / 1_000
        var index = 0
        // Promote values that would round up to 1000 of the current unit.
        let promotionThreshold = asCallCost ? 999.995 : 999.95
        while index < units.count - 1 && abs(scaled) >= promotionThreshold {
            scaled /= 1_000
            index += 1
        }
        let formatted = asCallCost ? callCost(scaled) : scaled.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
        return formatted + units[index]
    }

    init(height: CGFloat, compact: Bool, hasNote: Bool) {
        self.compact = compact
        top = compact ? height * 26 / 821 : 12
        bottom = compact ? max(10, height * 23 / 821) : 16
        gap = compact ? height * 16 / 821 : 8
        header = compact ? height * 105 / 821 : 28
        tiles = compact ? height * 161 / 821 : 65
        footer = compact ? height * 145 / 821 : 49
        note = hasNote && !compact ? 26 : 0
        let spacing = gap * (note > 0 ? 4 : 3)
        panels = max(0, height - top - bottom - header - tiles - footer - note - spacing)
    }
}
