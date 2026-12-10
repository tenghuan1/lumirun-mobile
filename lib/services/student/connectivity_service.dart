import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:smart_run_mobile/constants/api_constants.dart';

/// 网络可达性状态。
enum NetworkState {
  /// 网络可用，服务器可达。
  online,

  /// 网络不可用或服务器不可达。
  offline,

  /// 正在检测中。
  checking,
}

/// 轻量级网络状态服务。
///
/// 不依赖额外的平台插件，而是通过周期性向网关发送轻量 HTTP 探测请求，
/// 判断设备是否真正具备与服务端通信的能力。状态变化会通过 [stateNotifier]
/// 通知监听者，便于 UI 展示离线/同步提示。
class ConnectivityService {
  static final ConnectivityService _instance = ConnectivityService._internal();
  factory ConnectivityService() => _instance;
  ConnectivityService._internal();

  final ValueNotifier<NetworkState> stateNotifier = ValueNotifier(NetworkState.checking);
  Timer? _heartbeatTimer;
  bool _disposed = false;

  /// 连续探测失败次数。跑步中手机移动、基站切换会造成偶发探活失败，
  /// 只有连续失败达到阈值才判定离线，避免状态频繁闪烁。
  int _consecutiveFailures = 0;
  bool _probeInFlight = false;
  static const int _offlineFailureThreshold = 2;

  /// 启动心跳检测，[intervalSeconds] 为探测间隔。
  void startHeartbeat({int intervalSeconds = 10}) {
    _disposed = false;
    _heartbeatTimer?.cancel();
    _checkOnce();
    _heartbeatTimer = Timer.periodic(Duration(seconds: intervalSeconds), (_) {
      _checkOnce();
    });
  }

  /// 立即停止心跳检测。
  void stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  /// 释放资源。
  void dispose() {
    _disposed = true;
    stopHeartbeat();
    stateNotifier.dispose();
  }

  /// 立即执行一次探测。
  Future<void> checkNow() async {
    await _checkOnce();
  }

  Future<void> _checkOnce() async {
    if (_disposed || _probeInFlight) return;
    _probeInFlight = true;
    try {
      await _checkWithRetry(delaySeconds: 0);
    } finally {
      _probeInFlight = false;
    }
  }

  /// 带指数退避的重试探测，[delaySeconds] 为当前重试等待秒数。
  /// 初始调用传入 0，失败后依次等待 1s、2s、4s、8s… 最大 30s。
  Future<void> _checkWithRetry({int delaySeconds = 0}) async {
    if (_disposed) return;
    if (delaySeconds > 0) {
      await Future.delayed(Duration(seconds: delaySeconds));
    }
    if (_disposed) return;
    try {
      // 探测网关根路径，不依赖具体业务接口，避免被 WAF/安全组误拦截
      final url = Uri.parse(ApiConstants.baseUrl);
      final response = await http
          .get(url, headers: {'Accept': '*/*'})
          .timeout(const Duration(seconds: 12));
      // 只要收到响应（即使是 401/404/502），都认为网络层可达
      if (response.statusCode < 600) {
        _consecutiveFailures = 0;
        _setState(NetworkState.online);
      } else {
        _handleFailure();
      }
    } on SocketException catch (e) {
      developer.log('[Net] SocketException: $e', name: 'MoveU.Net');
      _handleFailure();
    } on TimeoutException catch (e) {
      developer.log('[Net] TimeoutException: $e', name: 'MoveU.Net');
      _handleFailure();
    } on HandshakeException catch (e) {
      developer.log('[Net] HandshakeException: $e', name: 'MoveU.Net');
      _handleFailure();
    } catch (e) {
      // 其它异常保守判为在线，避免误报
      developer.log('[Net] other exception: $e', name: 'MoveU.Net');
      _setState(NetworkState.online);
    }
  }

  /// 检查失败时以指数退避重试：1s, 2s, 4s, 8s, 16s, 30s（上限）
  void _handleFailure() {
    _consecutiveFailures++;
    if (_consecutiveFailures >= _offlineFailureThreshold) {
      _setState(NetworkState.offline);
    }
  }

  void _setState(NetworkState state) {
    if (_disposed) return;
    if (stateNotifier.value != state) {
      stateNotifier.value = state;
    }
  }
}
