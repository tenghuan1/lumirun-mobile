import UIKit
import Flutter

#if canImport(ActivityKit)
import ActivityKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // iOS 27 起 UIKit 强制 UIScene 生命周期，插件注册要放到引擎初始化回调里
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LiveActivityBridge") {
      let channel = FlutterMethodChannel(
        name: "com.smartrun/live_activity",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { call, result in
        RunLiveActivity.handle(call: call, result: result)
      }
    }
  }
}

/// 跑步实时活动桥接：Dart 侧在开始/更新/结束时调用，
/// 由 iOS 在锁屏与灵动岛渲染里程和用时。
enum RunLiveActivity {
  static func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard #available(iOS 16.2, *) else {
      result(false)
      return
    }
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "start":
      let name = args["name"] as? String ?? "跑步"
      let distance = (args["distanceKm"] as? NSNumber)?.doubleValue ?? 0
      let elapsed = args["elapsedSeconds"] as? Int ?? 0
      let startedAt = Date(timeIntervalSince1970: ((args["startedAtMs"] as? NSNumber)?.doubleValue ?? 0) / 1000)
      RunActivityManager.shared.start(
        name: name, distanceKm: distance, elapsedSeconds: elapsed, startedAt: startedAt, result: result)
    case "update":
      let distance = (args["distanceKm"] as? NSNumber)?.doubleValue ?? 0
      let elapsed = args["elapsedSeconds"] as? Int ?? 0
      let startedAt = Date(timeIntervalSince1970: ((args["startedAtMs"] as? NSNumber)?.doubleValue ?? 0) / 1000)
      RunActivityManager.shared.update(distanceKm: distance, elapsedSeconds: elapsed, startedAt: startedAt, result: result)
    case "end":
      RunActivityManager.shared.end(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

#if canImport(ActivityKit)
@available(iOS 16.2, *)
final class RunActivityManager {
  static let shared = RunActivityManager()
  private var activity: Activity<RunActivityAttributes>?

  func start(name: String, distanceKm: Double, elapsedSeconds: Int, startedAt: Date,
             result: @escaping FlutterResult) {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      result(false)
      return
    }
    // 先结束残留的旧活动，避免锁屏出现多条横幅
    for old in Activity<RunActivityAttributes>.activities {
      Task { await old.end(nil, dismissalPolicy: .immediate) }
    }
    let attributes = RunActivityAttributes(studentName: name)
    let state = RunActivityAttributes.ContentState(
      distanceKm: distanceKm, elapsedSeconds: elapsedSeconds, startedAt: startedAt)
    do {
      activity = try Activity.request(
        attributes: attributes,
        content: ActivityContent(state: state, staleDate: nil)
      )
      result(true)
    } catch {
      result(false)
    }
  }

  func update(distanceKm: Double, elapsedSeconds: Int, startedAt: Date,
              result: @escaping FlutterResult) {
    guard let activity else {
      result(false)
      return
    }
    let state = RunActivityAttributes.ContentState(
      distanceKm: distanceKm, elapsedSeconds: elapsedSeconds, startedAt: startedAt)
    Task {
      await activity.update(ActivityContent(state: state, staleDate: nil))
      result(true)
    }
  }

  func end(result: @escaping FlutterResult) {
    guard let activity else {
      result(false)
      return
    }
    Task {
      await activity.end(nil, dismissalPolicy: .immediate)
      self.activity = nil
      result(true)
    }
  }
}
#endif
