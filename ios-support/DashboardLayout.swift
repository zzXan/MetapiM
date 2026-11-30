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

    static func relativeChange(_ current: Double?, _ baseline: Double?) -> String {
        guard let current, current.isFinite else { return "—" }
        guard let baseline, baseline.isFinite, baseline >= 0 else { return "无同期数据" }
        if baseline == 0 { return current == 0 ? "0%" : "同期为零" }
        let percent = (current - baseline) / baseline * 100
        guard percent.isFinite else { return "—" }
        if abs(percent) < 0.05 { return "0%" }
        return (percent > 0 ? "↑ " : "↓ ") + String(format: "%+.1f", percent) + "%"
    }

    static func abbreviated(_ value: Double) -> String? {
        guard value.isFinite, abs(value) >= 1_000 else { return nil }
        let units = ["K", "M", "B", "T"]
        var scaled = value / 1_000
        var index = 0
        // Promote values that would round up to 1000 of the current unit.
        while index < units.count - 1 && abs(scaled) >= 999.95 {
            scaled /= 1_000
            index += 1
        }
        let formatted = scaled.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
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
