import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// 跑步步频采集服务（防骑行/电动车代跑）。
///
/// 人跑步的步频通常在 140~190 步/分，步行约 90~120 步/分，
/// 而骑行、滑板、电动车没有对应的落脚节奏。服务端通过
/// 「GPS 速度很快但步频接近 0」这一矛盾识别非跑步方式刷里程。
///
/// 只在跑步期间采集（暂停/结束时立刻停止），避免常驻耗电。
class StepCounterService {
  StepCounterService._();

  /// 步频统计窗口（秒）。10 秒既能平滑偶然抖动，又能跟上配速变化。
  static const int _windowSeconds = 10;

  /// 加速度峰值阈值（m/s²，已剔除重力分量）。
  static const double _peakThreshold = 1.6;

  /// 迟滞下限：必须回落到该值以下才允许计下一次，避免一次落脚重复计数。
  static const double _valleyThreshold = 0.6;

  /// 两次有效踏步的最小间隔（毫秒），对应上限 240 步/分。
  static const int _minStepIntervalMs = 260;

  /// 低通滤波系数，抑制高频噪声造成的误计步。
  static const double _smoothing = 0.3;

  static StreamSubscription<UserAccelerometerEvent>? _subscription;
  static final List<DateTime> _stepTimes = [];
  static bool _peakArmed = true;
  static DateTime? _lastStepAt;
  static double _smoothMagnitude = 0;

  /// 本次采集是否至少检测到过一次落脚。
  /// 用于区分「传感器不可用」（不上报，服务端跳过判定）
  /// 和「传感器正常但当前静止」（上报 0，服务端可据此判定异常）。
  static bool _hasEverDetected = false;

  /// 当前步频（步/分）。最近 10 秒内没有有效落脚节奏时返回 0。
  static int get stepRate {
    _prune();
    if (_stepTimes.length < 2) return 0;
    return (_stepTimes.length * 60 / _windowSeconds).round();
  }

  /// 步频数据是否可信可用。不可用时调用方应上报 null。
  static bool get sensorReady => _subscription != null && _hasEverDetected;

  static bool get isRunning => _subscription != null;

  static void start() {
    if (_subscription != null) return;
    _reset();
    try {
      _subscription = userAccelerometerEventStream(
        samplingPeriod: const Duration(milliseconds: 20),
      ).listen(_onEvent, onError: (Object _) {});
    } catch (e) {
      // 设备无加速度计或传感器被占用时静默降级：不上报步频，
      // 服务端会因步频覆盖率不足而跳过判定，不影响跑步流程。
      debugPrint('[StepCounter] 启动失败: $e');
      _subscription = null;
    }
  }

  static void stop() {
    _subscription?.cancel();
    _subscription = null;
    _reset();
  }

  static void _reset() {
    _stepTimes.clear();
    _peakArmed = true;
    _lastStepAt = null;
    _smoothMagnitude = 0;
    _hasEverDetected = false;
  }

  static void _onEvent(UserAccelerometerEvent event) {
    final magnitude = math.sqrt(
      event.x * event.x + event.y * event.y + event.z * event.z,
    );
    _smoothMagnitude = _smoothMagnitude == 0
        ? magnitude
        : _smoothMagnitude * (1 - _smoothing) + magnitude * _smoothing;

    if (_peakArmed && _smoothMagnitude > _peakThreshold) {
      final now = DateTime.now();
      if (_lastStepAt == null ||
          now.difference(_lastStepAt!).inMilliseconds >= _minStepIntervalMs) {
        _stepTimes.add(now);
        _lastStepAt = now;
        _hasEverDetected = true;
        _prune();
      }
      _peakArmed = false;
    } else if (!_peakArmed && _smoothMagnitude < _valleyThreshold) {
      _peakArmed = true;
    }
  }

  static void _prune() {
    final cutoff = DateTime.now().subtract(const Duration(seconds: _windowSeconds));
    _stepTimes.removeWhere((t) => t.isBefore(cutoff));
  }
}
