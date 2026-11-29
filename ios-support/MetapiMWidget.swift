import SwiftUI
import WidgetKit
import AppIntents

struct RefreshMetapiWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "刷新 MetapiM"
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        guard let group = SharedGroup.resolve() else { throw URLError(.userAuthenticationRequired) }
        try await WidgetNetwork.refresh(group: group)
        WidgetCenter.shared.reloadTimelines(ofKind: "MetapiMWidget")
        return .result()
    }
}

struct Entry: TimelineEntry { let date: Date; let snapshot: Snapshot?; var issue: String? = nil }
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(read()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            var entry = read()
            let lastUpdate = entry.snapshot.flatMap { $0.walletBalance == nil ? nil : Snapshot.parseDate($0.generatedAt) }
            if lastUpdate.map({ Date().timeIntervalSince($0) > 120 }) ?? true,
               let group = SharedGroup.resolve(), WidgetSession.read(group: group) != nil {
                do {
                    try await WidgetNetwork.refresh(group: group)
                    entry = read()
                } catch { entry.issue = "刷新失败，保留上次数据" }
            }
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(1800))))
        }
    }
    func read() -> Entry {
        guard let group = SharedGroup.resolve() else {
            return Entry(date: .now, snapshot: nil, issue: "App Group 不可用，请检查重签共享权限")
        }
        guard let text = UserDefaults(suiteName: group)?.string(forKey: "metapim.snapshot"),
              let data = text.data(using: .utf8) else {
            return Entry(date: .now, snapshot: nil, issue: "没有共享快照，请在 App 刷新并查看错误提示")
        }
        do {
            return Entry(date: .now, snapshot: try JSONDecoder().decode(Snapshot.self, from: data))
        } catch {
            return Entry(date: .now, snapshot: nil, issue: "共享快照解析失败，请更新 App 后重新刷新")
        }
    }
}
@main
struct MetapiMWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MetapiMWidget", provider: Provider()) { Summary(entry: $0) }
            .configurationDisplayName("MetapiM")
            .description("API 费用、调用趋势与中转站余额")
            .supportedFamilies([.systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}
