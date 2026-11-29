import Foundation

@main
struct DashboardLayoutTests {
    static func main() {
        for height in [CGFloat(141), 148, 155, 170, 175] {
            let layout = DashboardLayout(height: height, compact: true, hasNote: false)
            precondition(layout.panels >= 29 && layout.footer >= 32 && layout.bottom >= 13)
            precondition(layout.top + layout.header + layout.tiles + layout.panels + layout.footer + layout.gap * 3 <= height - layout.bottom)
            precondition(layout.shortPanels == (layout.panels < 58))
            precondition((1...3).contains(layout.balanceRows))
        }
        let screenshot = DashboardLayout(height: 175, compact: true, hasNote: false)
        precondition(screenshot.balanceRows == 3 && !screenshot.shortPanels)
        let plain = DashboardLayout(height: 338, compact: false, hasNote: false)
        precondition(plain.balanceRows == 4)
        let withNote = DashboardLayout(height: 338, compact: false, hasNote: true)
        precondition(plain.panels - withNote.panels == withNote.note + withNote.gap)
        precondition(withNote.top + withNote.header + withNote.tiles + withNote.panels + withNote.footer + withNote.note + withNote.gap * 4 <= 338 - withNote.bottom)
        print("PASS: widget height budgets, footer clearance and optional note")
    }
}
