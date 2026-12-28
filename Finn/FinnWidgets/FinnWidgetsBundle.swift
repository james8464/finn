import SwiftUI
import WidgetKit

/// the widget extension: the last measured set on the home screen, and the set in progress as a
/// Live Activity. Views are in the app's `Widgets/` folder, shared with this target.
@main
struct FinnWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LastSetWidget()
        SetLiveActivityWidget()
    }
}

// MARK: - Last set

struct LastSetEntry: TimelineEntry {
    let date: Date
    let snapshot: LastSetSnapshot?
    let isPreview: Bool
}

/// Read the App Group once per history change. Future entries use the same
/// saved set and let the relative date change while Finn is closed.
struct LastSetProvider: TimelineProvider {
    func placeholder(in context: Context) -> LastSetEntry {
        LastSetEntry(
            date: .now,
            snapshot: LastSetSnapshot(
                exerciseName: "Squat",
                exerciseKey: "bodyweightSquat",
                reps: 12,
                capturedAt: .now,
                partlyVisible: false
            ),
            isPreview: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (LastSetEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LastSetEntry>) -> Void) {
        let entry = current()
        var entries = [entry]
        if let snapshot = entry.snapshot {
            for date in LastSetWidgetView.labelChanges(for: snapshot.capturedAt, after: entry.date) {
                entries.append(LastSetEntry(date: date, snapshot: snapshot, isPreview: false))
            }
        }
        completion(Timeline(entries: entries, policy: .never))
    }

    private func current() -> LastSetEntry {
        LastSetEntry(date: .now, snapshot: SharedSetStore.appGroup?.read(), isPreview: false)
    }
}

struct LastSetWidget: Widget {
    static let kind = "ai.mwm.build.challenge.team.08.widgets.last-set"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: LastSetProvider()) { entry in
            LastSetWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Last set")
        .description("Your last measured set, and a tap to start the next one.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LastSetWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LastSetEntry

    var body: some View {
        LastSetWidgetView(snapshot: entry.snapshot, family: family, now: entry.date, isPreview: entry.isPreview)
    }
}

// MARK: - Set in progress

struct SetLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FinnSetActivityAttributes.self) { context in
            SetActivityLockScreenView(attributes: context.attributes, state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(context.attributes.exerciseName)
                            if context.attributes.demoInput {
                                DemoTag()
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        Text(context.state.reps == 1 ? "1 rep" : "\(context.state.reps) reps")
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("elapsed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(context.attributes.startedAt, style: .timer)
                            .font(.title3.weight(.medium))
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Counted on your iPhone. Tap to come back to the set.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                SetActivityCompactLeading(state: context.state)
            } compactTrailing: {
                SetActivityCompactTrailing(attributes: context.attributes)
            } minimal: {
                SetActivityMinimal(attributes: context.attributes, state: context.state)
            }
            .keylineTint(.primary)
        }
    }
}
