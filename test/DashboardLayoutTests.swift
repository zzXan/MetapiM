import Foundation

@main
struct DashboardLayoutTests {
    static func main() {
        precondition(DashboardLayout.relativeChange(125, 100) == "↑ +25.0%")
        precondition(DashboardLayout.relativeChange(0, 100) == "↓ -100.0%")
        precondition(DashboardLayout.relativeChange(0, 0) == "0%")
        precondition(DashboardLayout.relativeChange(125, 0) == "同期为零")
        precondition(DashboardLayout.relativeChange(125, nil) == "无同期数据")
        for height in [CGFloat(141), 148, 155, 170, 175] {
            let layout = DashboardLayout(height: height, compact: true, hasNote: false)
            precondition(abs((layout.top + layout.header + layout.gap) / height - 0.179) < 0.002)
            precondition(abs(layout.tiles / height - 0.196) < 0.002)
            precondition(abs(layout.footer / height - 0.177) < 0.002)
            precondition(layout.bottom >= 10 && layout.footerSideInset >= 6)
            precondition(abs(layout.top + layout.header + layout.tiles + layout.panels + layout.footer + layout.gap * 3 + layout.bottom - height) < 0.01)
            precondition((1...3).contains(layout.balanceRows))
        }
        let screenshot = DashboardLayout(height: 523, compact: true, hasNote: false)
        precondition(screenshot.balanceRows == 3)
        precondition(DashboardLayout.abbreviated(24_432) == "24.4K")
        precondition(DashboardLayout.abbreviated(51_510) == "51.5K")
        precondition(DashboardLayout.abbreviated(8_126_744) == "8.1M")
        precondition(DashboardLayout.abbreviated(999_999) == "1M")
        precondition(DashboardLayout.abbreviated(-1_000) == "-1K")
        precondition(DashboardLayout.abbreviated(999) == nil && DashboardLayout.abbreviated(.infinity) == nil)
        let plain = DashboardLayout(height: 338, compact: false, hasNote: false)
        precondition(plain.balanceRows == 4)
        let withNote = DashboardLayout(height: 338, compact: false, hasNote: true)
        precondition(plain.panels - withNote.panels == withNote.note + withNote.gap)
        precondition(withNote.top + withNote.header + withNote.tiles + withNote.panels + withNote.footer + withNote.note + withNote.gap * 4 <= 338 - withNote.bottom)
        print("PASS: widget height budgets, footer clearance and optional note")
    }
}
