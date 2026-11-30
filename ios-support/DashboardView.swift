import SwiftUI
import WidgetKit

struct Summary: View {
    let entry: Entry
    init(entry: Entry) { self.entry = entry }

    @Environment(\.widgetFamily) private var family
    private let ink = Color(rgb: 0x151723)
    private let muted = Color(rgb: 0x646976)
    private let blue = Color(rgb: 0x2869ed)
    private let green = Color(rgb: 0x159353)
    private let red = Color(rgb: 0xdb475b)
    private let purple = Color(rgb: 0x8955de)
    private var today: Snapshot? { entry.snapshot.flatMap { $0.isToday(at: entry.date) ? $0 : nil } }
    private var current: Snapshot.Period? { today?.current }
    private var previous: Snapshot.Period? { today?.previous }

    var body: some View {
        GeometryReader { geometry in
            let compact = family == .systemMedium
            let inset: CGFloat = max(6, geometry.size.width * 24 / 1681)
            let columnGap = geometry.size.width * 15 / 1681
            let scale = min(geometry.size.width / 355, geometry.size.height / 175)
            let layout = DashboardLayout(height: geometry.size.height, compact: compact, hasNote: note != nil)
            VStack(spacing: layout.gap) {
                header(height: layout.header)
                metrics(scale: scale, gap: columnGap).frame(height: layout.tiles)
                HStack(spacing: columnGap) {
                    chartPanel(scale: scale)
                        .frame(width: max(0, (geometry.size.width - inset * 2 - columnGap) / 2), height: layout.panels)
                    siteBalancePanel(scale: scale, maxRows: layout.balanceRows)
                        .frame(maxWidth: .infinity).frame(height: layout.panels)
                }
                footer(scale: scale, sideInset: layout.footerSideInset).frame(height: layout.footer)
                if let note {
                    Text(note).font(.system(size: 9)).foregroundStyle(muted).lineLimit(2).frame(height: layout.note)
                }
            }
            .padding(.horizontal, inset).padding(.top, layout.top).padding(.bottom, layout.bottom)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
        .foregroundStyle(ink)
        .containerBackground(Color(rgb: 0xfcfcfd), for: .widget)
    }

    private func metrics(scale: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            tile("今日请求数", number(current.map { Double($0.requests) }), "iphone", blue, 0xf3f7fe,
                 delta(current.map { Double($0.requests) }, previous.map { Double($0.requests) }), current?.requestSeries.map { Optional(Double($0)) } ?? [], scale: scale,
                 short: abbreviated(current.map { Double($0.requests) }))
            tile("缓存命中率", percent(current?.cacheRate), "cylinder.split.1x2.fill", green, 0xf6f8f8,
                 rateDelta(current?.cacheRate, previous?.cacheRate), current?.cacheSeries ?? [], scale: scale)
            tile("失败请求数", number(current?.failures.map { Double($0) }), "exclamationmark.circle.fill", red, 0xfdf5f7,
                 delta(current?.failures.map { Double($0) }, previous?.failures.map { Double($0) }), current?.failureSeries?.map { Optional(Double($0)) } ?? [], scale: scale,
                 short: abbreviated(current?.failures.map { Double($0) }))
            tile("API费用", current?.estimatedCost.map { String(format: "$%.4f", $0) } ?? "—", "dollarsign", purple, 0xf9f5fe,
                 delta(current?.estimatedCost, previous?.estimatedCost), current?.costSeries ?? [], scale: scale,
                 short: abbreviated(current?.estimatedCost).map { "$" + $0 })
        }
    }

    private var note: String? {
        guard family != .systemMedium else { return nil }
        return entry.issue ?? (entry.snapshot?.historyLimited == true ? "日志未完整读取，调用统计暂不可用" : nil)
    }

    private func header(height: CGFloat) -> some View {
        HStack(spacing: height * 0.32) {
            Text("M").font(.system(size: height * 0.65, weight: .black, design: .rounded)).italic()
                .foregroundStyle(LinearGradient(colors: [Color(rgb: 0x4ba1ff), blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: height * 1.15, height: height * 0.96)
                .background(Color(rgb: 0xe6efff), in: RoundedRectangle(cornerRadius: 5))
            Text("MetapiM").font(.system(size: height * 0.56, weight: .bold)).lineLimit(1)
            Spacer()
            Button(intent: RefreshMetapiWidgetIntent()) {
                Image(systemName: "arrow.clockwise").font(.system(size: height * 0.57, weight: .semibold))
                    .frame(width: height * 1.5, height: height).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("刷新小组件")
        }.padding(.horizontal, height * 0.3).frame(height: height)
    }

    private func tile(_ title: String, _ value: String, _ icon: String, _ tint: Color, _ fill: UInt32,
                      _ change: String, _ series: [Double?], scale: CGFloat, short: String? = nil) -> some View {
        GeometryReader { box in
            let w = box.size.width
            HStack(spacing: w * 0.025) {
                badge(icon, tint, min(w * 0.22, 20 * scale))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 6.4 * scale, weight: .semibold)).foregroundStyle(muted).minimumScaleFactor(0.75)
                    fittingNumber(value, short: short).font(.system(size: 10.5 * scale, weight: .bold))
                    trendText(change, size: 5.6 * scale)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .lineLimit(1).padding(.leading, w * 0.035).padding(.trailing, w * 0.28)
            .frame(width: w, height: box.size.height, alignment: .leading)
            .overlay(alignment: .bottomTrailing) {
                let recent = Array(series.suffix(6))
                if recent.contains(where: { $0 != nil }) {
                    graph(recent, tint, grid: false)
                        .frame(width: w * 0.25, height: box.size.height * 0.32)
                        .padding(.trailing, w * 0.035).padding(.bottom, box.size.height * 0.17)
                        .accessibilityHidden(true)
                }
            }
        }
        .background(Color(rgb: fill), in: RoundedRectangle(cornerRadius: 7 * scale))
        .overlay(RoundedRectangle(cornerRadius: 7 * scale).strokeBorder(tint.opacity(0.12), lineWidth: 0.55))
    }

    private func chartPanel(scale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3 * scale) {
            heading("今日调用情况", "chart.bar.fill", size: 7.4 * scale)
            if let current, let start = today?.dayStart, !current.requestSeries.isEmpty {
                let step = max(1, Int(ceil(Double(current.requestSeries.max() ?? 0) / 3)))
                HStack(spacing: 3) {
                    VStack(spacing: 0) { ForEach([3, 2, 1, 0], id: \.self) { tick in
                        numericText(String(tick * step)).font(.system(size: 5.6 * scale)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.6)
                        if tick > 0 { Spacer(minLength: 0) }
                    } }.frame(width: 12 * scale, alignment: .trailing)
                    graph(current.requestSeries.map { Optional(Double($0)) }, blue, grid: true, ceiling: Double(step) * 3)
                }
                hourAxis(start: start, count: current.requestSeries.count, scale: scale)
            } else {
                unavailable(today?.historyLimited == true ? "今日日志未完整读取" : (entry.issue ?? "暂无今日数据"))
            }
        }.padding(6 * scale).frame(maxWidth: .infinity, maxHeight: .infinity).background(panel)
    }

    private func hourAxis(start: Date, count: Int, scale: CGFloat) -> some View {
        let tickCount = min(count, 5)
        return HStack(spacing: 1) {
            ForEach(0..<tickCount, id: \.self) { tick in
                let index = Int((Double(tick * (count - 1)) / Double(max(1, tickCount - 1))).rounded())
                if tick > 0 { Spacer(minLength: 0) }
                numericText(clock(start.addingTimeInterval(Double(index) * 3600), seconds: false))
            }
        }.font(.system(size: 5.7 * scale)).foregroundStyle(muted).lineLimit(1).padding(.leading, 15 * scale)
    }

    private func siteBalancePanel(scale: CGFloat, maxRows: Int) -> some View {
        VStack(alignment: .leading, spacing: 2 * scale) {
            heading("中转站余额", "cube.fill", size: 7.4 * scale)
            if let balances = entry.snapshot?.siteBalances, !balances.isEmpty {
                let rows = Array(balances.prefix(maxRows))
                let maximum = rows.compactMap(\.totalBalance).max() ?? 0
                VStack(spacing: 1.5 * scale) {
                    ForEach(rows.indices, id: \.self) { index in
                        let row = rows[index]
                        let tint = [blue, purple, green, Color(rgb: 0x14a692)][index]
                        let value = row.totalBalance.map { String(format: "$%.2f", $0) } ?? "—"
                        let ratio = maximum > 0 ? max(0, (row.totalBalance ?? 0) / maximum) : 0
                        VStack(spacing: 1 * scale) {
                            HStack(spacing: 3 * scale) {
                                Text(row.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                fittingNumber(value, short: row.totalBalance.flatMap(DashboardLayout.abbreviated).map { "$" + $0 })
                                    .fontWeight(.semibold).monospacedDigit()
                                    .frame(maxWidth: 44 * scale, alignment: .trailing)
                            }.font(.system(size: 6.5 * scale, weight: .medium))
                            GeometryReader { bounds in
                                Capsule().fill(Color(rgb: 0xedeef3)).overlay(alignment: .leading) {
                                    Capsule().fill(tint.gradient).frame(width: bounds.size.width * CGFloat(ratio))
                                }
                            }.frame(height: 2.8 * scale)
                                .accessibilityHidden(true)
                        }
                        .frame(maxHeight: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }.frame(maxHeight: .infinity, alignment: .center)
            } else {
                unavailable(entry.snapshot?.siteBalances == nil ? "站点余额暂不可用" : "暂无中转站")
            }
        }.padding(5 * scale).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(panel)
    }

    private func footer(scale: CGFloat, sideInset: CGFloat) -> some View {
        GeometryReader { bounds in
            let width = max(0, (bounds.size.width - sideInset * 2) / 4)
            let latency = current?.averageLatency
            HStack(spacing: 0) {
                foot("平均耗时", latency.map { number($0) + " ms" } ?? "—", "bolt.fill", green,
                     delta(latency, previous?.averageLatency), scale: scale, short: abbreviated(latency).map { $0 + " ms" })
                    .frame(width: width).overlay(alignment: .trailing) { footerDivider }
                foot("输入Tokens", number(current?.input), "arrow.down.to.line", purple,
                     delta(current?.input, previous?.input), scale: scale, short: abbreviated(current?.input))
                    .frame(width: width).overlay(alignment: .trailing) { footerDivider }
                foot("输出Tokens", number(current?.output), "arrow.up.to.line", Color(rgb: 0x14a692),
                     delta(current?.output, previous?.output), scale: scale, short: abbreviated(current?.output))
                    .frame(width: width).overlay(alignment: .trailing) { footerDivider }
                foot("更新时间", entry.snapshot.flatMap { Snapshot.parseDate($0.generatedAt) }.map { clock($0) } ?? "—",
                     "clock.fill", muted, entry.issue == nil && entry.snapshot != nil ? "● 自动刷新" : "—", scale: scale, status: true)
                    .frame(width: width)
            }.padding(.horizontal, sideInset).frame(width: bounds.size.width, height: bounds.size.height)
        }.background(panel)
    }

    private var footerDivider: some View {
        Rectangle().fill(Color(rgb: 0xe5eaf3)).frame(width: 0.5).padding(.vertical, 4)
    }

    private func foot(_ title: String, _ value: String, _ icon: String, _ tint: Color, _ change: String, scale: CGFloat, short: String? = nil, status: Bool = false) -> some View {
        HStack(spacing: 2.5 * scale) {
            badge(icon, tint, 15 * scale)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 6.2 * scale, weight: .semibold)).foregroundStyle(muted).minimumScaleFactor(0.75)
                if status {
                    fittingNumber(value, short: nil).font(.system(size: 8.9 * scale, weight: .bold))
                    trendText(change, size: 5.4 * scale)
                } else {
                    ViewThatFits(in: .horizontal) {
                        footerPair(value, change, scale: scale)
                        if let short { footerPair(short, change, scale: scale) }
                        VStack(alignment: .leading, spacing: 0) {
                            fittingNumber(value, short: short).font(.system(size: 8.9 * scale, weight: .bold))
                            trendText(change, size: 5.2 * scale)
                        }
                    }
                }
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.horizontal, 3 * scale).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(title)，\(value)，\(change)"))
    }

    private func footerPair(_ value: String, _ change: String, scale: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2 * scale) {
            numericText(value).font(.system(size: 8.9 * scale, weight: .bold))
            trendText(change, size: 5.2 * scale)
        }.fixedSize(horizontal: true, vertical: false)
    }

    private func fittingNumber(_ value: String, short: String?) -> some View {
        ViewThatFits(in: .horizontal) {
            numericText(value).fixedSize(horizontal: true, vertical: false)
            numericText(short ?? value).minimumScaleFactor(0.6)
        }.lineLimit(1).accessibilityLabel(Text(value))
    }

    private func numericText(_ value: String) -> Text {
        Text(value).kerning(-0.25)
    }

    private func abbreviated(_ value: Double?) -> String? {
        value.flatMap(DashboardLayout.abbreviated)
    }

    private func badge(_ icon: String, _ tint: Color, _ size: CGFloat) -> some View {
        Image(systemName: icon).font(.system(size: size * 0.53, weight: .bold)).foregroundStyle(tint)
            .frame(width: size, height: size).background(tint.opacity(0.13), in: Circle())
    }
    private func heading(_ title: String, _ icon: String, size: CGFloat = 9) -> some View {
        Label {
            Text(title).minimumScaleFactor(0.8)
        } icon: {
            Image(systemName: icon).foregroundStyle(blue)
        }.font(.system(size: size, weight: .bold)).lineLimit(1)
    }
    private var panel: some View {
        RoundedRectangle(cornerRadius: 8).fill(.white)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(rgb: 0xe5eaf3), lineWidth: 0.7))
    }
    private func unavailable(_ text: String) -> some View {
        Text(text).font(.system(size: 8)).foregroundStyle(muted).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func trendText(_ value: String, size: CGFloat = 7) -> some View {
        let label = value.hasPrefix("●") ? Text(value) : numericText(value)
        return label.font(.system(size: size, weight: .medium)).lineLimit(1).minimumScaleFactor(0.65)
            .foregroundStyle(value.hasPrefix("↓") ? red : (value.hasPrefix("↑") || value.hasPrefix("●") ? green : muted))
    }
    private func number(_ value: Double?) -> String { value.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—" }
    private func percent(_ value: Double?) -> String { value.map { String(format: "%.1f%%", $0 * 100) } ?? "—" }
    private func clock(_ date: Date, seconds: Bool = true) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = seconds ? "HH:mm:ss" : "HH:mm"
        return formatter.string(from: date)
    }
    private func delta(_ value: Double?, _ previous: Double?) -> String {
        guard let value, let previous, previous > 0 else { return "—" }
        return change((value - previous) / previous * 100, unit: "%")
    }
    private func rateDelta(_ value: Double?, _ previous: Double?) -> String {
        guard let value, let previous else { return "—" }
        return change((value - previous) * 100, unit: "pp")
    }
    private func change(_ value: Double, unit: String) -> String {
        if abs(value) < 0.05 { return "0" + unit }
        return (value > 0 ? "↑ " : "↓ ") + String(format: "%+.1f", value) + unit
    }

    private func graph(_ values: [Double?], _ tint: Color, grid: Bool, ceiling: Double? = nil) -> some View {
        Canvas { context, size in
            let bottom = max(1, size.height - 2)
            let recorded = values.compactMap { $0 }
            guard !recorded.isEmpty else { return }
            let lower = grid ? 0 : (recorded.min() ?? 0)
            let span = max(0.00001, (ceiling ?? recorded.max() ?? 1) - lower)
            if grid {
                var guides = Path()
                for index in 0...3 {
                    let y = 2 + (bottom - 2) * CGFloat(index) / 3
                    guides.move(to: CGPoint(x: 0, y: y)); guides.addLine(to: CGPoint(x: size.width, y: y))
                }
                for index in 0...4 {
                    let x = 2 + (size.width - 4) * CGFloat(index) / 4
                    guides.move(to: CGPoint(x: x, y: 2)); guides.addLine(to: CGPoint(x: x, y: bottom))
                }
                context.stroke(guides, with: .color(Color(rgb: 0xe9eaf0)), lineWidth: 0.5)
            }
            for segment in values.indices.split(whereSeparator: { values[$0] == nil }) {
                let points = segment.compactMap { index -> CGPoint? in
                    guard let value = values[index] else { return nil }
                    return CGPoint(x: 2 + (size.width - 4) * CGFloat(index) / CGFloat(max(1, values.count - 1)),
                                   y: bottom - CGFloat((value - lower) / span) * (bottom - 2))
                }
                guard let first = points.first, let last = points.last else { continue }
                var line = Path(); line.move(to: first)
                for (left, right) in zip(points, points.dropFirst()) {
                    let midX = (left.x + right.x) / 2
                    line.addCurve(to: right, control1: CGPoint(x: midX, y: left.y), control2: CGPoint(x: midX, y: right.y))
                }
                if points.count > 1 {
                    var area = line
                    area.addLine(to: CGPoint(x: last.x, y: bottom)); area.addLine(to: CGPoint(x: first.x, y: bottom)); area.closeSubpath()
                    context.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(grid ? 0.22 : 0.12), tint.opacity(0.025)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: bottom)))
                }
                context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: grid ? 1.35 : 0.9, lineCap: .round, lineJoin: .round))
                if grid || points.count == 1 { for point in points {
                    let radius: CGFloat = !grid ? 1 : (point == last ? 2.5 : 1.35)
                    context.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)), with: .color(tint))
                } }
            }
        }
    }
}

private extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
