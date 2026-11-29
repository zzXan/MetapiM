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

    var balanceRows: Int { panels < 36 ? 1 : (panels < 42 ? 2 : (compact ? 3 : 4)) }

    init(height: CGFloat, compact: Bool, hasNote: Bool) {
        self.compact = compact
        top = compact ? height * 26 / 821 : 12
        bottom = compact ? height * 23 / 821 : 16
        gap = compact ? height * 16 / 821 : 8
        header = compact ? height * 105 / 821 : 28
        tiles = compact ? height * 161 / 821 : 65
        footer = compact ? height * 145 / 821 : 49
        note = hasNote && !compact ? 26 : 0
        let spacing = gap * (note > 0 ? 4 : 3)
        panels = max(0, height - top - bottom - header - tiles - footer - note - spacing)
    }
}
