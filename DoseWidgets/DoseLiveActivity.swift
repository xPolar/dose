import ActivityKit
import SwiftUI
import WidgetKit

struct DoseLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DoseActivityAttributes.self) { context in
            DoseLockScreenView(attributes: context.attributes, state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.92))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ElapsedLabel(attributes: context.attributes, state: context.state)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MilestoneLabel(state: context.state, stale: context.isStale)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DoseIslandExpandedBottom(attributes: context.attributes, state: context.state, stale: context.isStale)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    ElapsedRing(start: context.attributes.takenAt, end: context.state.endAt, color: Palette.phase(context.state.phase), size: 16)
                    Text(context.attributes.code.isEmpty ? "IR" : context.attributes.code)
                        .font(.mono(11, .semibold))
                        .foregroundStyle(Palette.release(context.attributes.code))
                }
            } compactTrailing: {
                CompactTrailing(state: context.state, stale: context.isStale)
            } minimal: {
                ElapsedRing(start: context.attributes.takenAt, end: context.state.endAt, color: Palette.phase(context.state.phase), size: 16)
            }
            .keylineTint(Palette.phase(context.state.phase))
        }
    }
}
