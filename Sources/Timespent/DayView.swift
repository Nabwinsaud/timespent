import SwiftUI

/// The window under the menu bar icon.
struct MainView: View {
    @ObservedObject var recorder: Recorder
    let loginProblem: String?

    /// Room under the menu bar. A small screen scrolls instead of cutting off the bottom.
    let maxHeight: CGFloat
    @State private var height: CGFloat = 600

    var body: some View {
        ScrollView {
            ContentView(history: recorder.history, now: recorder.now,
                        problem: recorder.problem.map { "Not recording: \($0)" } ?? loginProblem,
                        deleteHistory: recorder.deleteHistory)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, maxHeight))
    }
}

struct ContentView: View {
    let history: History
    let now: Date
    let problem: String?
    let deleteHistory: () -> Void

    @State private var daysAgo = 0
    @State private var hovered: Date?

    /// The last seven days, today last.
    private var week: [Day] {
        (0..<7).reversed().map { ago in
            Day(containing: Calendar.autoupdatingCurrent.date(byAdding: .day, value: -ago, to: now)!, history: history, now: now)
        }
    }

    var body: some View {
        let week = week
        let day = week[6 - daysAgo]
        VStack(alignment: .leading, spacing: 18) {
            header(day)
            WeekStrip(week: week, daysAgo: $daysAgo)
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.callout)
            }
            if day.isEmpty { emptyDay(day) } else { details(day) }
            Footer(deleteHistory: deleteHistory)
        }
        .padding(20)
        .frame(width: 380)
        .background(alignment: .top) {
            LinearGradient(colors: [.awake.opacity(0.22), .asleep.opacity(0.12), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(height: 260)
                .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
        }
    }

    private func emptyDay(_ day: Day) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "moon.zzz.fill").font(.system(size: 40)).foregroundStyle(Color.asleep).accessibilityHidden(true)
            Text("Nothing recorded").font(.system(.title2, design: .rounded, weight: .semibold))
            Text("Timespent was not running, and macOS has no record of this day.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func details(_ day: Day) -> some View {
        headline(day)
        VStack(alignment: .leading, spacing: 10) {
            reading(day)
            DayBar(day: day, hovered: $hovered)
            HourLabels(day: day)
            if !day.battery.isEmpty { BatteryChart(day: day, hovered: $hovered) }
        }
        Legend(day: day)
        Highlights(day: day)
        AppList(apps: day.apps)
    }

    private func header(_ day: Day) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Group {
                switch daysAgo {
                case 0: Text("Today")
                case 1: Text("Yesterday")
                default: Text(day.interval.start, format: .dateTime.weekday(.wide))
                }
            }
            .font(.headline)
            Spacer()
            Text(day.interval.start, format: .dateTime.day().month(.wide)).foregroundStyle(.secondary)
        }
    }

    private func headline(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(durationText(day.awake))
                .font(.system(size: 52, weight: .semibold, design: .rounded))
                .contentTransition(.numericText())
            Text("awake, \(durationText(day.active)) of it active")
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// One line that explains the bar, or the spot under the pointer.
    private func reading(_ day: Day) -> some View {
        HStack(spacing: 6) {
            if let hovered, let segment = day.segments.last(where: { $0.start <= hovered }), hovered < segment.end {
                Circle().fill(segment.state.color).frame(width: 8, height: 8)
                Text(segment.state.name).fontWeight(.medium).lineLimit(1)
                Text(timeRange(segment)).foregroundStyle(.secondary)
                Spacer()
                Text(durationText(segment.duration)).fontWeight(.medium)
            } else {
                Text("Your day").fontWeight(.medium)
                Spacer()
                Text("Point at the bar for details").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .monospacedDigit()
        .frame(height: 18)
    }
}

// MARK: Charts

/// Awake time of the last seven days. A click shows that day.
private struct WeekStrip: View {
    let week: [Day]
    @Binding var daysAgo: Int

    var body: some View {
        let most = max(week.map(\.awake).max() ?? 0, 3600)
        HStack(spacing: 6) {
            ForEach(week.indices, id: \.self) { index in
                let day = week[index], selected = index == 6 - daysAgo
                Button { daysAgo = 6 - index } label: {
                    VStack(spacing: 5) {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            MacState.away.color.frame(height: 34 * day.away / most)
                            Color.awake.frame(height: 34 * day.active / most)
                        }
                        .frame(width: 18, height: 34)
                        .background(.primary.opacity(0.06))
                        .clipShape(.rect(cornerRadius: 4))
                        Text(day.interval.start, format: .dateTime.weekday(.abbreviated))
                            .font(.caption.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? .primary : .secondary)
                    }
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(.primary.opacity(selected ? 0.1 : 0), in: .rect(cornerRadius: 10))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("\(durationText(day.awake)) awake")
                .accessibilityLabel(Text(day.interval.start, format: .dateTime.weekday(.wide).day().month(.wide)))
                .accessibilityValue("\(durationText(day.awake)) awake")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

private struct DayBar: View {
    let day: Day
    @Binding var hovered: Date?

    var body: some View {
        Canvas { context, size in
            context.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 9))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.primary.opacity(0.06)))
            for block in day.blocks {
                let start = day.position(block.start) * size.width, end = day.position(block.end) * size.width
                // Neighbours get a small gap, unless that would swallow a short block.
                let width = max(end - start - (end - start > 4 ? 1.5 : 0), 0.75)
                let shape = Path(roundedRect: CGRect(x: start, y: 0, width: width, height: size.height),
                                 cornerRadius: min(3, width / 3))
                context.fill(shape, with: .color(block.state.color))
            }
        }
        .modifier(HoverLine(day: day, hovered: $hovered))
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel("Your day")
        .accessibilityValue(day.blocks.filter { $0.duration >= 60 && $0.state != .untracked }
            .map { "\($0.state.isActive ? "Active" : $0.state.name) \(timeRange($0))" }.joined(separator: ", "))
    }
}

private struct BatteryChart: View {
    let day: Day
    @Binding var hovered: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Battery").fontWeight(.medium)
                Spacer()
                Text(text).foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.callout)
            Canvas { context, size in
                let points = day.battery.map {
                    CGPoint(x: day.position($0.date) * size.width,
                            y: 1 + (size.height - 2) * (1 - Double($0.percent) / 100))
                }
                var line = Path()
                line.addLines(points)
                var area = line
                area.addLine(to: CGPoint(x: points.last!.x, y: size.height))
                area.addLine(to: CGPoint(x: points[0].x, y: size.height))
                context.fill(area, with: .color(.primary.opacity(0.08)))
                context.stroke(line, with: .color(.primary.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                context.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(.primary.opacity(0.12)))
            }
            .modifier(HoverLine(day: day, hovered: $hovered))
            .frame(height: 36)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        if let hovered, let point = day.battery.last(where: { $0.date <= hovered }) {
            return "\(point.percent)%\(point.charger ? ", charging" : "") at \(hovered.formatted(date: .omitted, time: .shortened))"
        }
        guard let last = day.battery.last else { return "" }
        return "\(day.batteryUsed)% used on battery, \(day.interval.end > .now ? "now" : "ended at") \(last.percent)%"
    }
}

private struct HoverLine: ViewModifier {
    let day: Day
    @Binding var hovered: Date?

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            content
                .overlay(alignment: .leading) {
                    if let hovered {
                        Capsule().fill(.primary).frame(width: 2)
                            .offset(x: day.position(hovered) * geometry.size.width - 1)
                    }
                }
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        hovered = day.interval.start.addingTimeInterval(day.interval.duration * point.x / geometry.size.width)
                    case .ended:
                        hovered = nil
                    }
                }
        }
    }
}

private struct HourLabels: View {
    let day: Day

    var body: some View {
        Canvas { context, size in
            for mark in day.clockMarks {
                let text = Text(mark, format: .dateTime.hour()).font(.caption).foregroundStyle(.secondary)
                let anchor: UnitPoint = mark == day.interval.start ? .topLeading : mark == day.interval.end ? .topTrailing : .top
                context.draw(text, at: CGPoint(x: day.position(mark) * size.width, y: 0), anchor: anchor)
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

// MARK: Numbers

private struct Legend: View {
    let day: Day

    var body: some View {
        HStack(alignment: .top) {
            item("Active", day.active, .awake)
            item("Away", day.away, MacState.away.color)
            item("Asleep", day.asleep, .asleep)
            item("Off", day.off, MacState.off.color)
            if day.untracked >= 60 { item("Not tracked", day.untracked, MacState.untracked.color) }
        }
    }

    private func item(_ name: String, _ time: TimeInterval, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2.5).fill(color)
                    .strokeBorder(.primary.opacity(0.25), lineWidth: name == "Not tracked" ? 1 : 0)
                    .frame(width: 9, height: 9)
                Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }
            Text(durationText(time)).font(.callout.weight(.medium)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct Highlights: View {
    let day: Day

    var body: some View {
        HStack(spacing: 10) {
            tile("Longest sleep", "moon.fill", .asleep, day.longestSleep)
            tile("Longest stretch", "sun.max.fill", .awake, day.longestStretch)
        }
    }

    private func tile(_ title: String, _ icon: String, _ color: Color, _ segment: Segment?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon).foregroundStyle(color).accessibilityHidden(true)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.caption)
            Text(segment.map { durationText($0.duration) } ?? "None")
                .font(.system(.title3, design: .rounded, weight: .semibold))
            Text(segment.map(timeRange) ?? " ").font(.caption).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

private struct AppList: View {
    let apps: [Day.AppUse]
    @State private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Apps").font(.callout.weight(.medium))
                Spacer()
                if apps.count > 5 {
                    Button(showsAll ? "Show less" : "Show all \(apps.count)") { showsAll.toggle() }
                        .buttonStyle(.link)
                        .font(.callout)
                }
            }
            if apps.isEmpty {
                Text("No apps recorded. They show up from the moment Timespent is installed.").font(.callout).foregroundStyle(.secondary)
            } else if showsAll {
                ScrollView { rows(apps) }.frame(height: 220)
            } else {
                rows(Array(apps.prefix(5)))
            }
        }
    }

    private func rows(_ apps: [Day.AppUse]) -> some View {
        VStack(spacing: 9) {
            ForEach(apps, id: \.app.id) { use in
                HStack(spacing: 10) {
                    Image(nsImage: icon(use.app)).resizable().frame(width: 26, height: 26).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(use.app.name).lineLimit(1)
                            Spacer()
                            Text(durationText(use.time)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .font(.callout)
                        GeometryReader { geometry in
                            Capsule().fill(.primary.opacity(0.07))
                            Capsule().fill(Color.awake)
                                .frame(width: max(4, geometry.size.width * use.time / (self.apps.first?.time ?? 1)))
                        }
                        .frame(height: 4)
                        .accessibilityHidden(true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func icon(_ app: AppID) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
}

private struct Footer: View {
    let deleteHistory: () -> Void
    @State private var asksToDelete = false

    var body: some View {
        HStack {
            if asksToDelete {
                Text("Delete everything recorded?")
                Spacer()
                Button("Cancel") { asksToDelete = false }
                Button("Delete", role: .destructive) {
                    deleteHistory()
                    asksToDelete = false
                }
                .tint(.red)
            } else {
                Button("Delete History…") { asksToDelete = true }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .font(.callout)
        .controlSize(.small)
    }
}

// MARK: Looks

private extension Day {
    /// 0 at the start of the day, 1 at its end.
    func position(_ date: Date) -> Double { date.timeIntervalSince(interval.start) / interval.duration }
}

private extension MacState {
    var name: String {
        switch self {
        case .active(let app): app.name
        case .screenOn: "Screen on"
        case .away: "Away"
        case .asleep: "Asleep"
        case .off: "Off"
        case .untracked: "Not tracked"
        }
    }

    var color: Color {
        switch self {
        case .active, .screenOn: .awake
        case .away: .awake.opacity(0.4)
        case .asleep: .asleep
        case .off: .primary.opacity(0.35)
        case .untracked: .primary.opacity(0.04)
        }
    }
}

private extension Color {
    /// Sunset orange and night violet: checked to stay apart for colour-blind readers in both modes.
    static let awake = adaptive(light: 0xF47230, dark: 0xE76624)
    static let asleep = adaptive(light: 0x6A4CE2, dark: 0x9887EF)

    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                           blue: Double(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

private func timeRange(_ segment: Segment) -> String {
    let style = Date.FormatStyle(date: .omitted, time: .shortened)
    return "\(segment.start.formatted(style)) – \(segment.end.formatted(style))"
}
