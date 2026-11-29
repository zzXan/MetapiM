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

    var shortPanels: Bool { panels < 58 }
    var balanceRows: Int { panels < 36 ? 1 : (panels < 42 ? 2 : (compact ? 3 : 4)) }

    init(height: CGFloat, compact: Bool, hasNote: Bool) {
        self.compact = compact
        top = compact ? 7 : 12
        bottom = compact ? 13 : 16
        gap = compact ? 3 : 8
        header = compact ? 18 : 28
        tiles = compact ? 33 : 65
        footer = compact ? 32 : 49
        note = hasNote && !compact ? 26 : 0
        let spacing = gap * (note > 0 ? 4 : 3)
        panels = max(0, height - top - bottom - header - tiles - footer - note - spacing)
    }
}
