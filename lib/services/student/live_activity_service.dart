import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// 跑步实时活动（iOS 锁屏横幅 / 灵动岛）桥接。
///
/// 仅 iOS 16.1 及以上生效：原生侧会检查系统版本与「实时活动」开关，
/// 未开启时直接返回 false，这里全部静默处理，不影响跑步流程。
class LiveActivityService {
  static const MethodChannel _channel = MethodChannel(
    'com.smartrun/live_activity',
  );

  static bool _active = false;

  /// 开始/恢复时创建横幅，重复调用会被忽略。
  static Future<void> start({
    required String name,
    required double distanceKm,
    required int elapsedSeconds,
  }) async {
    if (!Platform.isIOS || _active) return;
    _active = true;
    try {
      final ok = await _channel.invokeMethod<bool>('start', {
        'name': name,
        'distanceKm': distanceKm,
        'elapsedSeconds': elapsedSeconds,
        'startedAtMs': _startedAtMs(elapsedSeconds),
      });
      if (ok != true) _active = false;
    } catch (_) {
      _active = false;
    }
  }

  /// 更新里程。锁屏上的用时由系统计时器自动走秒，
  /// 这里把开始时间反推为「当前时刻 - 已用时」，暂停恢复后能自动校准。
  static Future<void> update({
    required double distanceKm,
    required int elapsedSeconds,
  }) async {
    if (!Platform.isIOS || !_active) return;
    try {
      await _channel.invokeMethod<bool>('update', {
        'distanceKm': distanceKm,
        'elapsedSeconds': elapsedSeconds,
        'startedAtMs': _startedAtMs(elapsedSeconds),
      });
    } catch (_) {}
  }

  /// 结束跑步或暂停时移除横幅。
  static Future<void> end() async {
    if (!Platform.isIOS || !_active) return;
    _active = false;
    try {
      await _channel.invokeMethod<bool>('end');
    } catch (_) {}
  }

  static int _startedAtMs(int elapsedSeconds) => DateTime.now()
      .subtract(Duration(seconds: elapsedSeconds))
      .millisecondsSinceEpoch;
}
