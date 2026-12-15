import Foundation

#if canImport(ActivityKit)
import ActivityKit

/// 跑步实时活动（锁屏横幅 / 灵动岛）的数据结构。
/// 主 App 与 Widget Extension 都需要编译本文件，因此不能放在任一 target 的私有目录逻辑里。
@available(iOS 16.1, *)
struct RunActivityAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    /// 已跑里程（公里）
    var distanceKm: Double
    /// 已用时（秒），仅用于兜底展示
    var elapsedSeconds: Int
    /// 开始时间，锁屏上用计时器样式自动走秒，避免每秒推送更新
    var startedAt: Date
  }

  /// 学生姓名（活动创建后不变）
  var studentName: String
}
#endif
