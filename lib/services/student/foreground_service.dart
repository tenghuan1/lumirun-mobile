import 'dart:io';
import 'package:flutter/services.dart';

/// Android 跑步前台服务封装。
///
/// 通过 MethodChannel 调用原生 ForegroundService，在跑步期间保持前台通知，
/// 避免应用在锁屏或切换至后台后被系统回收定位服务。
class ForegroundService {
  static const MethodChannel _channel = MethodChannel('com.smartrun.mobile/foreground');

  /// 用户点击「需要人脸核验」通知后的回调。
  static void Function()? _onFaceCheckRequest;

  /// 注册通知点击回调，并消费启动前遗留的核验请求。
  ///
  /// 冷启动场景下 MainActivity 先于 Flutter 页面创建，点击事件会暂存在原生侧，
  /// 这里主动取一次，避免"点了通知但没触发核验"。
  static Future<void> init({void Function()? onFaceCheckRequest}) async {
    if (!Platform.isAndroid) return;
    _onFaceCheckRequest = onFaceCheckRequest;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onFaceCheckRequest') {
        _onFaceCheckRequest?.call();
      }
      return null;
    });
    try {
      final pending = await _channel.invokeMethod<bool>('consumeFaceCheckRequest');
      if (pending == true) {
        _onFaceCheckRequest?.call();
      }
    } catch (_) {}
  }

  static Future<bool> startRun() async {
    if (!Platform.isAndroid) return true;
    try {
      final result = await _channel.invokeMethod<bool>('startRun');
      return result ?? true;
    } catch (e) {
      // 前台服务启动失败不应阻断跑步流程
      return false;
    }
  }

  static Future<bool> stopRun() async {
    if (!Platform.isAndroid) return true;
    try {
      final result = await _channel.invokeMethod<bool>('stopRun');
      return result ?? true;
    } catch (e) {
      return false;
    }
  }

  /// 更新通知栏显示的里程与时长。
  /// [statusLine] 用于展示"GPS 信号弱""轨迹同步异常"等副标题提示。
  static Future<bool> updateNotification({
    required double distanceKm,
    required int durationSeconds,
    String? statusLine,
  }) async {
    if (!Platform.isAndroid) return true;
    try {
      final result = await _channel.invokeMethod<bool>('updateNotification', {
        'distance': distanceKm,
        'duration': durationSeconds,
        'status': statusLine,
      });
      return result ?? true;
    } catch (e) {
      return false;
    }
  }

  /// 是否显示/清除「需要人脸核验」高优先级提醒。
  ///
  /// 锁屏状态下 TTS 语音可能被系统限制，该提醒走独立的高优先级通知通道
  /// （响铃 + 震动 + 锁屏可见），确保学生能及时感知，避免因未响应而白跑。
  static Future<bool> setFaceCheckAlert({required bool active}) async {
    if (!Platform.isAndroid) return true;
    try {
      final result = await _channel.invokeMethod<bool>('setFaceCheckAlert', {
        'active': active,
      });
      return result ?? true;
    } catch (e) {
      return false;
    }
  }
}
