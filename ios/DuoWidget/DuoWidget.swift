import SwiftUI
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif

// Duo widget extension: a Home Screen / Lock Screen widget with the Android phone's battery and signal, and the Live
// Activity the app starts while it is linked.

private let violet = Color(red: 0.42, green: 0.30, blue: 0.94)
private let pink = Color(red: 0.90, green: 0.31, blue: 0.55)

struct PhoneEntry: TimelineEntry {
    let date: Date
    let snapshot: DuoPhoneSnapshot?
}

struct PhoneProvider: TimelineProvider {
    func placeholder(in context: Context) -> PhoneEntry { PhoneEntry(date: Date(), snapshot: .placeholder) }
    func getSnapshot(in context: Context, completion: @escaping (PhoneEntry) -> Void) {
        completion(PhoneEntry(date: Date(), snapshot: context.isPreview ? .placeholder : DuoShared.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<PhoneEntry>) -> Void) {
        // The app reloads the widget when the Android phone's status changes; this is only a fallback refresh.
        completion(Timeline(entries: [PhoneEntry(date: Date(), snapshot: DuoShared.load())],
                            policy: .after(Date().addingTimeInterval(30 * 60))))
    }
}

struct SignalBars: View {
    let level: Int   // 0...4
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < level ? Color.primary : Color.primary.opacity(0.25))
                    .frame(width: 3, height: CGFloat(4 + i * 3))
            }
        }
    }
}

struct BatteryLabel: View {
    let level: Int; let charging: Bool
    var body: some View {
        Label("\(level)%", systemImage: charging ? "battery.100.bolt" : (level <= 20 ? "battery.25" : "battery.75"))
            .foregroundStyle(level <= 20 && !charging ? Color.red : Color.primary)
    }
}

struct PhoneWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PhoneEntry

    var body: some View {
        if let s = entry.snapshot {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.device).font(.headline).lineLimit(1)
                    BatteryLabel(level: s.battery, charging: s.charging).font(.caption)
                    if let sim = s.sims.first { HStack { SignalBars(level: sim.signal); Text(sim.net ?? "").font(.caption2) } }
                    if let u = s.unread, u > 0 { Label("\(u)", systemImage: "message.fill").font(.caption2) }
                }
            case .systemMedium:
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(violet.opacity(0.2), lineWidth: 8)
                        Circle().trim(from: 0, to: CGFloat(s.battery) / 100)
                            .stroke(LinearGradient(colors: [violet, pink], startPoint: .top, endPoint: .bottom),
                                    style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text("\(s.battery)%").font(.title3.weight(.bold).monospacedDigit())
                            if s.charging { Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.green) }
                        }
                    }
                    .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: s.linked ? "link" : "link.badge.plus").foregroundStyle(s.linked ? violet : .secondary)
                            Text(s.device).font(.headline).lineLimit(1)
                        }
                        ForEach(s.sims, id: \.self) { sim in
                            HStack(spacing: 6) {
                                SignalBars(level: sim.signal)
                                Text(sim.name).font(.caption.weight(.semibold)).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(sim.balance ?? sim.net ?? "").font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                        }
                        Spacer(minLength: 0)
                        Text(s.updated, style: .relative).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            case .accessoryCircular:
                Gauge(value: Double(s.battery), in: 0...100) { Image(systemName: "iphone.gen2") } currentValueLabel: { Text("\(s.battery)") }
                    .gaugeStyle(.accessoryCircular)
            default:
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: s.linked ? "link" : "link.badge.plus").foregroundStyle(s.linked ? violet : .secondary)
                        Text(s.device).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    BatteryLabel(level: s.battery, charging: s.charging).font(.title3.weight(.semibold))
                    ForEach(s.sims, id: \.self) { sim in
                        HStack(spacing: 6) {
                            SignalBars(level: sim.signal)
                            Text(sim.balance ?? sim.net ?? sim.name).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    Spacer(minLength: 0)
                    Text(s.updated, style: .relative).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "iphone.gen2").font(.title2).foregroundStyle(violet)
                Text("Open Duo").font(.caption.weight(.semibold))
            }
        }
    }
}

extension View {
    @ViewBuilder func duoWidgetBackground() -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { LinearGradient(colors: [violet.opacity(0.18), pink.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing) }
        } else {
            padding().background(LinearGradient(colors: [violet.opacity(0.18), pink.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

struct DuoPhoneWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DuoShared.widgetKind, provider: PhoneProvider()) { entry in
            PhoneWidgetView(entry: entry).duoWidgetBackground()
        }
        .configurationDisplayName("Android phone")
        .description("Battery, signal and credit of the Android phone Duo is linked to.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

#if canImport(ActivityKit)
@available(iOS 16.1, *)
struct DuoLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DuoActivityAttributes.self) { ctx in
            HStack(spacing: 14) {
                Image(systemName: ctx.state.linked ? "link" : "link.badge.plus").font(.title3).foregroundStyle(violet)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.attributes.device).font(.headline).lineLimit(1)
                    Text(ctx.state.linked ? String(localized: "Linked") : String(localized: "Not linked")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    BatteryLabel(level: ctx.state.battery, charging: ctx.state.charging).font(.subheadline.weight(.semibold))
                    HStack(spacing: 8) { ForEach(ctx.state.sims, id: \.self) { s in HStack(spacing: 3) { SignalBars(level: s.signal); Text(s.net ?? "").font(.caption2) } } }
                }
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.35))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label(ctx.attributes.device, systemImage: "iphone.gen2").font(.caption).lineLimit(1) }
                DynamicIslandExpandedRegion(.trailing) { BatteryLabel(level: ctx.state.battery, charging: ctx.state.charging).font(.caption) }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) { ForEach(ctx.state.sims, id: \.self) { s in HStack(spacing: 3) { SignalBars(level: s.signal); Text(s.net ?? s.name).font(.caption2) } } }
                }
            } compactLeading: {
                Image(systemName: ctx.state.linked ? "link" : "link.badge.plus").foregroundStyle(violet)
            } compactTrailing: {
                Text("\(ctx.state.battery)%").font(.caption2).foregroundStyle(ctx.state.battery <= 20 && !ctx.state.charging ? Color.red : Color.primary)
            } minimal: {
                Text("\(ctx.state.battery)").font(.caption2)
            }
        }
    }
}
#endif

@main
struct DuoWidgetBundle: WidgetBundle {
    var body: some Widget {
        DuoPhoneWidget()
        DuoLiveActivity()   // the extension's deployment target is iOS 16.2
    }
}
