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
    private var current: Snapshot.Period? { entry.snapshot?.current }
    private var previous: Snapshot.Period? { entry.snapshot?.previous }

    var body: some View {
        GeometryReader { geometry in
            let compact = family == .systemMedium
            let inset: CGFloat = compact ? 9 : 12
            let layout = DashboardLayout(height: geometry.size.height, compact: compact, hasNote: note != nil)
            VStack(spacing: layout.gap) {
                header(height: layout.header)
                HStack(spacing: 4) {
                    tile("总请求数", number(current.map { Double($0.requests) }), "iphone", blue, 0xf2f7ff,
                         delta(current.map { Double($0.requests) }, previous.map { Double($0.requests) }), current?.requestSeries.map { Optional(Double($0)) } ?? [])
                    tile("缓存命中率", percent(current?.cacheRate), "cylinder.split.1x2.fill", green, 0xf2f8f5,
                         rateDelta(current?.cacheRate, previous?.cacheRate), current?.cacheSeries ?? [])
                    tile("失败请求数", number(current?.failures.map { Double($0) }), "exclamationmark.circle.fill", red, 0xfdf3f6,
                         delta(current?.failures.map { Double($0) }, previous?.failures.map { Double($0) }), current?.failureSeries?.map { Optional(Double($0)) } ?? [])
                    tile("钱包余额", entry.snapshot?.walletBalance.map { String(format: "$%.2f", $0) } ?? "—", "dollarsign", purple, 0xf8f4ff,
                         delta(entry.snapshot?.walletBalance, entry.snapshot?.walletHistory?.dropLast().last?.balance),
                         entry.snapshot?.walletHistory?.map { Optional($0.balance) } ?? [])
                }.frame(height: layout.tiles)
                HStack(spacing: 6) {
                    chartPanel(short: layout.shortPanels, showTimes: layout.panels >= 42)
                        .frame(width: max(0, (geometry.size.width - inset * 2 - 6) * 0.49), height: layout.panels)
                    siteBalancePanel(short: layout.shortPanels, maxRows: layout.balanceRows)
                        .frame(maxWidth: .infinity).frame(height: layout.panels)
                }
                footer.frame(height: layout.footer)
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

    private var note: String? {
        guard family != .systemMedium else { return nil }
        return entry.issue ?? (entry.snapshot?.historyLimited == true ? "日志未完整读取，调用统计暂不可用" : nil)
    }

    private func header(height: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text("M").font(.system(size: height * 0.65, weight: .black, design: .rounded)).italic()
                .foregroundStyle(LinearGradient(colors: [Color(rgb: 0x4ba1ff), blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: height, height: height)
                .background(Color(rgb: 0xe6efff), in: RoundedRectangle(cornerRadius: 5))
            Text("MetapiM").font(.system(size: family == .systemMedium ? 15 : 17, weight: .bold)).lineLimit(1)
            Spacer()
            Button(intent: RefreshMetapiWidgetIntent()) {
                Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .semibold))
                    .frame(width: 34, height: height).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("刷新小组件")
        }.frame(height: height)
    }

    private func tile(_ title: String, _ value: String, _ icon: String, _ tint: Color, _ fill: UInt32,
                      _ change: String, _ series: [Double?]) -> some View {
        let compact = family == .systemMedium
        return VStack(alignment: .leading, spacing: compact ? 0 : 3) {
            HStack(spacing: 3) {
                badge(icon, tint, compact ? 10 : 16)
                Text(title).font(.system(size: compact ? 8 : 9, weight: .medium))
                    .foregroundStyle(muted).minimumScaleFactor(0.8)
            }
            Text(value).font(.system(size: compact ? 11 : 17, weight: .bold))
                .monospacedDigit().minimumScaleFactor(0.65)
            HStack(spacing: 2) {
                trendText(change).layoutPriority(1)
                Spacer(minLength: 0)
                if series.compactMap({ $0 }).count > 1 {
                    graph(series, tint, grid: false).frame(width: compact ? 17 : 23, height: compact ? 8 : 11)
                        .accessibilityHidden(true)
                }
            }
        }.lineLimit(1).padding(.horizontal, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Color(rgb: fill), tint.opacity(0.075)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tint.opacity(0.1), lineWidth: 0.5))
    }

    private func chartPanel(short: Bool, showTimes: Bool) -> some View {
        VStack(alignment: .leading, spacing: short ? 1 : 3) {
            HStack(spacing: 3) {
                heading(short ? "调用趋势" : "最近调用情况", "chart.bar.fill")
                Spacer(minLength: 0)
                Text("近 1 小时").font(.system(size: 7)).foregroundStyle(muted).lineLimit(1)
            }
            if let current, !current.requestSeries.isEmpty {
                let step = max(1, Int(ceil(Double(current.requestSeries.max() ?? 0) / 3)))
                HStack(spacing: 3) {
                    VStack(spacing: 0) { ForEach(short ? [3, 0] : [3, 2, 1, 0], id: \.self) { tick in
                        Text("\(tick * step)").font(.system(size: 6)).foregroundStyle(muted)
                        if tick > 0 { Spacer(minLength: 0) }
                    } }.frame(width: 16, alignment: .trailing)
                    graph(current.requestSeries.map { Optional(Double($0)) }, blue, grid: true, ceiling: Double(step) * 3)
                }
                if showTimes, let date = entry.snapshot.flatMap({ Snapshot.parseDate($0.generatedAt) }) {
                    HStack(spacing: 1) {
                        ForEach(family == .systemMedium ? [0, 2, 4] : [0, 1, 2, 3, 4], id: \.self) { index in
                            if index > 0 { Spacer(minLength: 0) }
                            Text(clock(date.addingTimeInterval(Double(index - 4) * 900), seconds: false))
                        }
                    }.font(.system(size: 6)).foregroundStyle(muted).padding(.leading, 18)
                }
            } else {
                unavailable(entry.snapshot?.historyLimited == true ? "近期日志未完整读取" : (entry.issue ?? "暂无数据"))
            }
        }.padding(short ? 3 : 5).frame(maxWidth: .infinity, maxHeight: .infinity).background(panel)
    }

    private func siteBalancePanel(short: Bool, maxRows: Int) -> some View {
        let compact = family == .systemMedium
        return VStack(alignment: .leading, spacing: short ? 1 : 3) {
            heading("中转站余额", "building.2.fill")
            if let balances = entry.snapshot?.siteBalances, !balances.isEmpty {
                let rows = Array(balances.prefix(maxRows))
                let maximum = rows.compactMap(\.totalBalance).max() ?? 0
                VStack(spacing: compact ? 2 : 7) {
                    ForEach(rows.indices, id: \.self) { index in
                        let row = rows[index]
                        let tint = [blue, purple, green, Color(rgb: 0x14a692)][index]
                        let value = row.totalBalance.map { String(format: "$%.2f", $0) } ?? "—"
                        let ratio = maximum > 0 ? max(0, (row.totalBalance ?? 0) / maximum) : 0
                        HStack(spacing: 4) {
                            Text(row.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            GeometryReader { bounds in
                                Capsule().fill(Color(rgb: 0xedeef3)).overlay(alignment: .leading) {
                                    Capsule().fill(tint.gradient).frame(width: bounds.size.width * CGFloat(ratio))
                                }
                            }.frame(width: compact ? 28 : 35, height: compact ? 3 : 5)
                                .accessibilityHidden(true)
                            Text(value).monospacedDigit().fontWeight(.semibold).lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .frame(width: compact ? 42 : 54, alignment: .trailing)
                        }
                        .font(.system(size: compact ? 8 : 10, weight: .medium))
                        .accessibilityElement(children: .combine)
                    }
                }.frame(maxHeight: .infinity, alignment: .center)
            } else {
                unavailable(entry.snapshot?.siteBalances == nil ? "站点余额暂不可用" : "暂无中转站")
            }
        }.padding(short ? 3 : 5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(panel)
    }

    private var footer: some View {
        HStack(spacing: 0) {
            foot("平均耗时", current?.averageLatency.map { number($0) + " ms" } ?? "—", "bolt.fill", green, delta(current?.averageLatency, previous?.averageLatency))
            Divider().padding(.vertical, 4)
            foot("输入 Tokens", number(current?.input), "arrow.down.to.line", purple, delta(current?.input, previous?.input))
            Divider().padding(.vertical, 4)
            foot("输出 Tokens", number(current?.output), "arrow.up.to.line", Color(rgb: 0x14a692), delta(current?.output, previous?.output))
            Divider().padding(.vertical, 4)
            foot("更新时间", entry.snapshot.flatMap { Snapshot.parseDate($0.generatedAt) }.map { clock($0) } ?? "—",
                 "clock.fill", muted, entry.issue == nil && entry.snapshot != nil ? "● 自动刷新" : "—")
        }.background(panel)
    }

    private func foot(_ title: String, _ value: String, _ icon: String, _ tint: Color, _ change: String) -> some View {
        HStack(spacing: 3) {
            if family != .systemMedium { badge(icon, tint, 18) }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 8)).foregroundStyle(muted).minimumScaleFactor(0.75)
                Text(value).font(.system(size: 10, weight: .bold)).monospacedDigit().minimumScaleFactor(0.7)
                trendText(change)
            }.lineLimit(1)
        }.padding(.horizontal, 5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func badge(_ icon: String, _ tint: Color, _ size: CGFloat) -> some View {
        Image(systemName: icon).font(.system(size: size * 0.53, weight: .bold)).foregroundStyle(tint)
            .frame(width: size, height: size).background(tint.opacity(0.13), in: Circle())
    }
    private func heading(_ title: String, _ icon: String) -> some View {
        Label {
            Text(title).minimumScaleFactor(0.8)
        } icon: {
            Image(systemName: icon).foregroundStyle(blue)
        }.font(.system(size: 9, weight: .bold)).lineLimit(1)
    }
    private var panel: some View {
        RoundedRectangle(cornerRadius: 8).fill(.white)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(rgb: 0xe5eaf3), lineWidth: 0.7))
    }
    private func unavailable(_ text: String) -> some View {
        Text(text).font(.system(size: 8)).foregroundStyle(muted).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func trendText(_ value: String) -> some View {
        Text(value).font(.system(size: 7, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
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
            guard values.count > 1, !recorded.isEmpty else { return }
            let lower = grid ? 0 : (recorded.min() ?? 0)
            let span = max(0.00001, (ceiling ?? recorded.max() ?? 1) - lower)
            if grid {
                var guides = Path()
                for index in 0...3 {
                    let y = 2 + (bottom - 2) * CGFloat(index) / 3
                    guides.move(to: CGPoint(x: 0, y: y)); guides.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(guides, with: .color(Color(rgb: 0xe9eaf0)), lineWidth: 0.5)
            }
            for segment in values.indices.split(whereSeparator: { values[$0] == nil }) {
                let points = segment.compactMap { index -> CGPoint? in
                    guard let value = values[index] else { return nil }
                    return CGPoint(x: 2 + (size.width - 4) * CGFloat(index) / CGFloat(values.count - 1),
                                   y: bottom - CGFloat((value - lower) / span) * (bottom - 2))
                }
                guard let first = points.first, let last = points.last else { continue }
                var line = Path(); line.move(to: first)
                for point in points.dropFirst() { line.addLine(to: point) }
                if grid {
                    var area = line
                    area.addLine(to: CGPoint(x: last.x, y: bottom)); area.addLine(to: CGPoint(x: first.x, y: bottom)); area.closeSubpath()
                    context.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.22), tint.opacity(0.035)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: bottom)))
                }
                context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: grid ? 1.35 : 0.9, lineCap: .round, lineJoin: .round))
                if grid { for point in points {
                    let radius: CGFloat = point == last ? 1.8 : 1.2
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
