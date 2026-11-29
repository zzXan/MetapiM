import Foundation

@main
struct DashboardLayoutTests {
    static func main() {
        for height in [CGFloat(141), 148, 155, 170, 175] {
            let layout = DashboardLayout(height: height, compact: true, hasNote: false)
            precondition(abs((layout.top + layout.header + layout.gap) / height - 0.179) < 0.002)
            precondition(abs(layout.tiles / height - 0.196) < 0.002)
            precondition(abs(layout.panels / height - 0.382) < 0.004)
            precondition(abs(layout.footer / height - 0.177) < 0.002)
            precondition(layout.bottom >= height * 0.027)
            precondition((1...3).contains(layout.balanceRows))
        }
        let screenshot = DashboardLayout(height: 523, compact: true, hasNote: false)
        precondition(abs(screenshot.panels - 200) < 1 && screenshot.balanceRows == 3)
        let plain = DashboardLayout(height: 338, compact: false, hasNote: false)
        precondition(plain.balanceRows == 4)
        let withNote = DashboardLayout(height: 338, compact: false, hasNote: true)
        precondition(plain.panels - withNote.panels == withNote.note + withNote.gap)
        precondition(withNote.top + withNote.header + withNote.tiles + withNote.panels + withNote.footer + withNote.note + withNote.gap * 4 <= 338 - withNote.bottom)
        print("PASS: widget height budgets, footer clearance and optional note")
    }
}
