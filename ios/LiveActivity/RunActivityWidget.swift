import SwiftUI
import WidgetKit

#if canImport(ActivityKit)
import ActivityKit

/// 锁屏横幅视图：左侧里程、右侧用时。
/// 用时用 `Text(_, style: .timer)` 由系统自动走秒，不需要 App 每秒推送更新，
/// 只有里程变化时才更新一次 ContentState，省电也更稳。
@available(iOS 16.1, *)
private struct RunLockScreenView: View {
  let context: ActivityViewContext<RunActivityAttributes>

  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: "figure.run")
        .font(.system(size: 24, weight: .semibold))
        .foregroundStyle(Color.yellow)

      VStack(alignment: .leading, spacing: 1) {
        Text("跑步中")
          .font(.caption2)
          .foregroundStyle(.secondary)
        HStack(alignment: .firstTextBaseline, spacing: 3) {
          Text(String(format: "%.2f", context.state.distanceKm))
            .font(.system(size: 26, weight: .bold, design: .rounded))
            .monospacedDigit()
          Text("公里")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }

      Spacer(minLength: 6)

      VStack(alignment: .trailing, spacing: 1) {
        Text("用时")
          .font(.caption2)
          .foregroundStyle(.secondary)
        Text(context.state.startedAt, style: .timer)
          .font(.system(size: 20, weight: .semibold, design: .rounded))
          .monospacedDigit()
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 14)
  }
}

@available(iOS 16.1, *)
struct RunActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RunActivityAttributes.self) { context in
      RunLockScreenView(context: context)
        .activityBackgroundTint(Color.black.opacity(0.45))
        .activitySystemActionForegroundColor(Color.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 6) {
            Image(systemName: "figure.run")
            Text(String(format: "%.2f 公里", context.state.distanceKm))
              .monospacedDigit()
          }
          .font(.callout)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(context.state.startedAt, style: .timer)
            .font(.callout)
            .monospacedDigit()
        }
        DynamicIslandExpandedRegion(.center) {
          Text(context.attributes.studentName)
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
      } compactLeading: {
        Image(systemName: "figure.run")
      } compactTrailing: {
        Text(String(format: "%.1f", context.state.distanceKm))
          .font(.caption2)
          .monospacedDigit()
      } minimal: {
        Image(systemName: "figure.run")
      }
    }
  }
}

@main
struct LiveActivityBundle: WidgetBundle {
  var body: some Widget {
    if #available(iOS 16.1, *) {
      RunActivityWidget()
    }
  }
}
#endif
