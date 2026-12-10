import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

export 'package:flutter/services.dart' show HapticFeedback;
import 'package:smart_run_mobile/models/student/run.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/services/student/connectivity_service.dart';
import 'package:smart_run_mobile/services/student/db_service.dart';
import 'package:smart_run_mobile/services/student/location_simulation_service.dart';
import 'package:smart_run_mobile/services/student/step_counter_service.dart';
import 'package:smart_run_mobile/utils/coordinate_utils.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

/// 定位服务。
///
/// 采用“FusedLocationProvider 优先 + LocationManager 兜底”的双引擎策略，
/// 以兼容国内缺少 GMS 的华为/国产定制系统。
/// 所有 GPS 原始坐标为 WGS84，在展示与上传前统一转换为 GCJ02，
/// 避免国内地图上出现偏移。
class LocationService {
  static bool _isRunning = false;
  static bool _isPaused = false;
  static int? _currentRunId;
  static List<LocationPoint> _pendingPoints = [];
  static DateTime? _lastUploadTime;
  static bool _uploading = false;
  static StreamSubscription<Position>? _locationSubscription;
  static StreamSubscription<SimPosition>? _simSubscription;
  static bool _simulationEnabled = false;
  static final List<void Function(double lat, double lng, double? speed, double? accuracy)> _locationListeners = [];

  // 网络状态监听，用于离线恢复后自动续传
  static final ConnectivityService _connectivity = ConnectivityService();
  static final ValueNotifier<NetworkState> networkStateNotifier = ValueNotifier(NetworkState.checking);
  static bool _networkListenerAdded = false;

  /// 服务端判定本次跑步已作废/已结束时回调（由跑步页注册），
  /// 用于及时停止上传并向用户说明原因，避免继续空转上传。
  static void Function(String reason)? onRunInvalidated;

  // 低通滤波，用于平滑 GPS 抖动（简化版）
  static double? _smoothLat;
  static double? _smoothLng;

  // 上一次计入里程并上传的原始 GCJ02 坐标。
  // 里程与上传必须使用原始坐标：低通平滑后的坐标会持续滞后于真实位置
  // （alpha 上限 0.4 时每秒只前进真实位移的 40%），造成里程被系统性压缩。
  // 平滑坐标仅用于地图渲染与实时界面展示。
  static double? _lastSmoothedLat;
  static double? _lastSmoothedLng;

  /// 上一次计入里程的定位时间，与服务端 GpxUtil 使用同一套「段速度」规则
  static DateTime? _lastAcceptedPointTime;
  /// 最近一次有效定位时间，用于判断 GPS 是否长时间无有效点
  static DateTime? _lastAcceptedPointAt;
  /// 里程累计的段速度上限（m/s），默认 12.5（45 km/h）。
  /// 学校把 speedMax 配得更高时（如开车测试）由 [setSegmentSpeedLimitKmh] 放宽，
  /// 与服务端 GpxUtil 使用同一规则，避免高速航段被判为漂移而丢失里程。
  static double _maxSegmentSpeedMps = 12.5;
  /// 单段允许的最大时间间隔（秒），超过则视为定位中断，不计入里程（与服务端一致）
  static const int _maxSegmentGapSeconds = 30;
  /// 连续上传失败次数与异常提示状态
  static int _uploadFailStreak = 0;
  static final ValueNotifier<bool> uploadIssueNotifier = ValueNotifier<bool>(false);

  // 重复定位投递去重：记录上一次处理的坐标与秒级时间戳
  static double? _lastRawLat;
  static double? _lastRawLng;
  static int _lastRawSec = 0;
  static int _rawCallCount = 0;

  // 累计跑步里程（米），用于 RunPage 不在前台时也能刷新首页信息栏
  static double _totalDistanceMeters = 0;
  static final ValueNotifier<double> distanceMetersNotifier = ValueNotifier(0.0);
  static const Distance _distanceCalc = Distance();

  // 最近一次高质量定位缓存（用于快速初始地图中心）
  static const _keyLastLat = 'last_known_lat';
  static const _keyLastLng = 'last_known_lng';
  static const _keyLastAccuracy = 'last_known_accuracy';
  static const _keyLastLocTime = 'last_known_loc_time';

  static void addLocationListener(void Function(double lat, double lng, double? speed, double? accuracy) listener) {
    _locationListeners.add(listener);
    _ensureLocationStream();
  }

  /// 是否启用了模拟位置模式（调试用）。
  static bool get simulationEnabled => _simulationEnabled;

  /// 启用模拟位置模式。
  /// 启用后会使用 [LocationSimulationService] 的模拟路线代替真实 GPS，
  /// 方便在模拟器或无 GPS 信号环境下测试跑步流程。
  static void enableSimulation() {
    // 仅允许 debug 构建启用，防止 release 中被用于代跑作弊
    if (!kDebugMode) return;
    if (_simulationEnabled) return;
    _simulationEnabled = true;
    // 模拟模式下不再采集真实步频，避免测试数据干扰服务端判定
    StepCounterService.stop();
    // 关闭真实 GPS 流，避免模拟位置与真实位置交替上报导致轨迹跳点。
    _locationSubscription?.cancel();
    _locationSubscription = null;
    // 强制重新订阅模拟位置流，避免旧的 _simSubscription 仍处于非空但已关闭状态。
    _simSubscription?.cancel();
    _simSubscription = null;
    // 重置平滑缓存与原始坐标缓存，避免真实 GPS 与模拟路线的历史差异影响新位置。
    _smoothLat = null;
    _smoothLng = null;
    _lastSmoothedLat = null;
    _lastSmoothedLng = null;
    _ensureLocationStream();
    // 若当前正在跑步，立即启动模拟路线移动；否则等待 startTracking 时再启动。
    if (_isRunning && !_isPaused) {
      LocationSimulationService().start(speedKmh: 9.0);
    }
  }

  /// 关闭模拟位置模式，恢复真实 GPS。
  static void disableSimulation() {
    _simulationEnabled = false;
    if (_isRunning && !_isPaused) {
      StepCounterService.start();
    }
    _simSubscription?.cancel();
    _simSubscription = null;
    LocationSimulationService().stop();
  }

  /// 按学校配置的 speedMax（km/h）调整里程计算的段速度上限。
  /// 配置不超过 45 km/h 时保持默认 12.5 m/s，不放松防作弊阈值。
  static void setSegmentSpeedLimitKmh(double? speedMaxKmh) {
    final limit = (speedMaxKmh ?? 15.0) / 3.6;
    _maxSegmentSpeedMps = limit > 12.5 ? limit : 12.5;
  }

  /// 提前启动网络状态监听，让跑步页右上角的同步/离线提示在进入页面后就能更新。
  static void startNetworkCheck() {
    _initNetworkListener();
  }

  static void removeLocationListener(void Function(double lat, double lng, double? speed, double? accuracy) listener) {
    _locationListeners.remove(listener);
  }

  /// 默认强制使用原生 LocationManager，跳过 FusedLocationProvider。
  /// 国内 Android 手机普遍没有 GMS，Fused 会静默挂住不 emit 也不 error，
  /// 导致上层回退逻辑永远不会触发，GPS 一直卡在"搜索中"。
  /// LocationManager 直接走 GPS/基站/WiFi，无需 GMS，国内设备稳定可用。
  static LocationSettings _getLocationSettings({bool forceLocationManager = true}) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        forceLocationManager: forceLocationManager,
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: const Duration(milliseconds: 1000),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // iOS 必须显式允许后台定位并关闭系统自动暂停，否则锁屏后轨迹会中断
      return AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: false,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
    );
  }

  /// 建立定位流。
  /// 国内 Android 设备普遍缺少 GMS，FusedLocationProvider 会静默挂住不 emit 也不 error。
  /// 因此改为 **LocationManager 优先**（不需要 GMS），Fused 仅作为增强兜底。
  static Future<void> _ensureLocationStream() async {
    if (_simulationEnabled) {
      if (_simSubscription != null) {
        await _simSubscription!.cancel();
        _simSubscription = null;
      }
      final sim = LocationSimulationService();
      _simSubscription = sim.positionStream.listen(_onSimPosition);
      return;
    }

    if (_locationSubscription != null) return;
    await _checkPermissions();

    Stream<Position> createStream({required bool forceLocationManager}) {
      return Geolocator.getPositionStream(
        locationSettings: _getLocationSettings(forceLocationManager: forceLocationManager),
      );
    }

    // LocationManager 优先：国内无 GMS 是常态，Fused 会静默挂住。
    try {
      _locationSubscription = createStream(forceLocationManager: true).listen(
        _onPosition,
        onError: (e) => _tryFusedStream(),
      );
    } catch (e) {
      await _tryFusedStream();
    }
  }

  /// 增强兜底：LocationManager 流报错时，尝试 Fused（仅限有 GMS 的设备）。
  static Future<void> _tryFusedStream() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    await _locationSubscription?.cancel();
    _locationSubscription = null;
    try {
      _locationSubscription = Geolocator.getPositionStream(
        locationSettings: _getLocationSettings(forceLocationManager: false),
      ).listen(
        _onPosition,
        onError: (e) {
          // 两种都失败，只能交给 UI 层提示用户
        },
      );
    } catch (_) {}
  }

  /// 兜底：切换到 Android 原生 LocationManager（仅旧版调用链的回退入口）。
  static Future<void> _tryFallbackStream() async {
    await _ensureLocationStream();
  }

  static void _onPosition(Position data) async {
    await _handleRawPosition(
      lat: data.latitude,
      lng: data.longitude,
      speedMps: data.speed,
      accuracy: data.accuracy,
    );
  }

  static void _onSimPosition(SimPosition data) async {
    debugPrint('[LocDiag] simPos ${DateTime.now().millisecondsSinceEpoch} lat=${data.latitude.toStringAsFixed(6)} lng=${data.longitude.toStringAsFixed(6)}');
    await _handleRawPosition(
      lat: data.latitude,
      lng: data.longitude,
      speedMps: data.speedMps,
      accuracy: data.accuracy,
    );
  }

  static Future<void> _handleRawPosition({
    required double lat,
    required double lng,
    required double speedMps,
    required double accuracy,
  }) async {
    if (lat == 0 && lng == 0) return;

    // 诊断：统计 _handleRawPosition 调用频率，确认是否存在多订阅重复投递
    _rawCallCount++;
    if (_rawCallCount % 10 == 1) {
      debugPrint('[LocDiag] _handleRawPosition #$_rawCallCount at ${DateTime.now().millisecondsSinceEpoch} sim=$_simulationEnabled subs=$_simSubscription');
    }

    // 同一次定位可能被多个订阅者/多条定位通道重复投递（真实 GPS 的 Fused 与
    // 原生 LocationManager 兜底流会短暂并存，模拟流重新订阅时也可能重叠）。
    // 完全相同的坐标在同一秒内只处理一次，避免里程重复累加与点位重复上传。
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (lat == _lastRawLat && lng == _lastRawLng && nowSec == _lastRawSec) return;
    _lastRawLat = lat;
    _lastRawLng = lng;
    _lastRawSec = nowSec;

    developer.log('[Loc] raw lat=$lat lng=$lng speedMps=$speedMps acc=$accuracy sim=$_simulationEnabled running=$_isRunning runId=$_currentRunId', name: 'MoveU.Loc');

    // WGS84 -> GCJ02 纠偏，用于地图展示与后端落盘
    final gcj = CoordinateUtils.wgs84ToGcj02(lat, lng);
    final gcjLat = gcj.lat;
    final gcjLng = gcj.lng;

    // 模拟位置本身无 GPS 噪声，直接采用原始坐标，避免低通滤波造成里程膨胀。
    // 真实 GPS 做低通滤波，但降低 alpha 上限，减少抖动带来的距离高估。
    if (_simulationEnabled) {
      _smoothLat = gcjLat;
      _smoothLng = gcjLng;
    } else if (accuracy >= 0 && accuracy <= 200) {
      if (_smoothLat == null || _smoothLng == null) {
        _smoothLat = gcjLat;
        _smoothLng = gcjLng;
      } else {
        final alpha = (20 / accuracy).clamp(0.05, 0.4);
        _smoothLat = _smoothLat! + alpha * (gcjLat - _smoothLat!);
        _smoothLng = _smoothLng! + alpha * (gcjLng - _smoothLng!);
      }
    }

    final emitLat = _smoothLat ?? gcjLat;
    final emitLng = _smoothLng ?? gcjLng;

    _notifyListeners(emitLat, emitLng, speedMps, accuracy);

    if (!_isRunning || _currentRunId == null || _isPaused) return;

    // 过滤明显不可靠的点。
    // 国产机在楼宇/树荫下常见 55-100m 的基站+网络定位精度，原 60m 的硬门槛会把
    // 整场跑步的点位全部丢弃，导致里程恒为 0。这里放宽到 150m，再用与精度
    // 自适应的跳点阈值剔除明显瞬移，兼顾可用性与准确性。
    if (accuracy < 0 || accuracy > 150) return;

    try {
      // 里程累计与上传统一使用原始 GCJ02 坐标（gcjLat/gcjLng），
      // 平滑坐标只用于地图渲染。此前用平滑坐标计算会导致里程系统性偏少：
      // 低通滤波每步只向真实位置靠近 alpha（≤0.4），跑得越快落后越多。
      final now = DateTime.now();
      // 系统多普勒速度接近 0 时视为静止：直接跳过，避免原地 GPS 噪声累积出里程
      if (speedMps >= 0 && speedMps < 0.5) {
        _lastAcceptedPointAt = now;
        return;
      }
      // 静止抖动阈值：随定位精度自适应（精度越差噪声越大），
      // 位移小于该值时视为原地不动，不累计里程也不上传点位。
      final minMoveMeters = (accuracy * 0.25).clamp(1.0, 6.0);
      if (_lastSmoothedLat != null && _lastSmoothedLng != null && _lastAcceptedPointTime != null) {
        final meters = _distanceCalc.as(
          LengthUnit.Meter,
          LatLng(_lastSmoothedLat!, _lastSmoothedLng!),
          LatLng(gcjLat, gcjLng),
        );
        if (meters < minMoveMeters) {
          // 原地或微抖动：只刷新"定位存活"时间，不推进里程基准点，
          // 这样长时间静止后再移动时，段间隔仍按真实时间计算并被速度上限拦截。
          _lastAcceptedPointAt = now;
          return;
        }
        final rawDt = now.difference(_lastAcceptedPointTime!).inMilliseconds / 1000.0;
        final effectiveDt = rawDt < 1 ? 1.0 : rawDt;
        // 与服务端 GpxUtil 完全同规则：段速度超过 12.5 m/s 或间隔超过 30 秒视为
        // GPS 漂移/定位中断，不计入里程，避免客户端显示里程高于服务端导致误判。
        if (effectiveDt <= _maxSegmentGapSeconds && meters / effectiveDt <= _maxSegmentSpeedMps) {
          _totalDistanceMeters += meters;
          distanceMetersNotifier.value = _totalDistanceMeters;
        }
        developer.log('[Loc] move meters=${meters.toStringAsFixed(2)} dt=${effectiveDt.toStringAsFixed(1)}s total=${_totalDistanceMeters.toStringAsFixed(2)}', name: 'MoveU.Loc');
      }
      _lastSmoothedLat = gcjLat;
      _lastSmoothedLng = gcjLng;
      _lastAcceptedPointTime = now;
      _lastAcceptedPointAt = now;

      // 后端 school:runConfig 中的 speedMin/speedMax 单位为 km/h，
      // 而 Geolocator 返回的 speed 为 m/s，上传前转换为 km/h 避免单位不一致导致跑步被误作废。
      final speedKmh = speedMps * 3.6;
      final point = LocationPoint(
        longitude: gcjLng,
        latitude: gcjLat,
        locTime: DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
        speed: speedKmh,
        gpsAccuracy: accuracy.toInt(),
        // 步频随点位上报，服务端据此识别「速度快但没在跑」的骑行/电动车代跑。
        // 传感器不可用时上报 null，服务端按覆盖率自动跳过该判定。
        stepRate: StepCounterService.sensorReady ? StepCounterService.stepRate : null,
      );

      _pendingPoints.add(point);
      await DbService.insertLocationPoint(_currentRunId!, point);
      await DbService.updateRunSessionDistance(_currentRunId!, _totalDistanceMeters);
      _tryUploadPoints();

      // 缓存精度较好的定位点，用于下次快速初始地图中心
      if (accuracy > 0 && accuracy <= 80) {
        _saveLastKnownLocation(emitLat, emitLng, accuracy);
      }
    } catch (e) {
      // 点位处理异常时静默丢弃，避免影响跑步流程
    }
  }

  static void _notifyListeners(double lat, double lng, double? speedMps, double? accuracy) {
    for (final listener in List.from(_locationListeners)) {
      listener(lat, lng, speedMps, accuracy);
    }
  }

  static Future<void> _saveLastKnownLocation(double lat, double lng, double accuracy) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_keyLastLat, lat);
      await prefs.setDouble(_keyLastLng, lng);
      await prefs.setDouble(_keyLastAccuracy, accuracy);
      await prefs.setInt(_keyLastLocTime, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  /// 读取最近一次缓存的高质量定位（GCJ02）。
  /// [maxAgeMinutes] 超过该时长的缓存将被视为无效。
  static Future<({double lat, double lng, double accuracy})?> getLastKnownLocation({int maxAgeMinutes = 30}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lat = prefs.getDouble(_keyLastLat);
      final lng = prefs.getDouble(_keyLastLng);
      final accuracy = prefs.getDouble(_keyLastAccuracy);
      final time = prefs.getInt(_keyLastLocTime);
      if (lat == null || lng == null || time == null) return null;
      final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(time));
      if (age.inMinutes > maxAgeMinutes) return null;
      return (lat: lat, lng: lng, accuracy: accuracy ?? 9999);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> checkPermissions() async {
    return await _checkPermissions();
  }

  static Future<bool> _checkPermissions() async {
    final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    developer.log('[LocDiag] serviceEnabled=$serviceEnabled', name: 'MoveU.Loc');
    if (!serviceEnabled) {
      developer.log('[LocDiag] Location service DISABLED by user → return false', name: 'MoveU.Loc');
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    developer.log('[LocDiag] checkPermission=$permission', name: 'MoveU.Loc');
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      developer.log('[LocDiag] after requestPermission=$permission', name: 'MoveU.Loc');
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return false;
      }
    }
    if (permission == LocationPermission.deniedForever) return false;
    return true;
  }

  /// 获取当前位置（GCJ02）。
  static Future<({double lat, double lng, double? accuracy})?> getCurrentLocation() async {
    if (!await _checkPermissions()) return null;
    try {
      final position = await _getPositionWithFallback(
        desiredAccuracy: LocationAccuracy.bestForNavigation,
      );
      if (position == null) return null;
      final gcj = CoordinateUtils.wgs84ToGcj02(position.latitude, position.longitude);
      return (lat: gcj.lat, lng: gcj.lng, accuracy: position.accuracy);
    } catch (e) {
      return null;
    }
  }

  /// 带兜底的位置获取：优先 LocationManager，Fused 作为增强兜底；每层都带超时防止挂死。
  static Future<Position?> _getPositionWithFallback({
    LocationAccuracy desiredAccuracy = LocationAccuracy.bestForNavigation,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    // 0) 先拿系统缓存的 last known position——瞬间返回，兜底"流不 emit"的场景
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final cached = await Geolocator.getLastKnownPosition(forceAndroidLocationManager: true);
        if (cached != null && cached.latitude != 0 && cached.longitude != 0) {
          developer.log('[LocDiag] getLastKnownPosition LM lat=${cached.latitude} lng=${cached.longitude} acc=${cached.accuracy}', name: 'MoveU.Loc');
          return cached;
        }
      } catch (e) {
        developer.log('[LocDiag] getLastKnownPosition LM error: $e', name: 'MoveU.Loc');
      }
      try {
        final cached = await Geolocator.getLastKnownPosition(forceAndroidLocationManager: false);
        if (cached != null && cached.latitude != 0 && cached.longitude != 0) {
          developer.log('[LocDiag] getLastKnownPosition Fused lat=${cached.latitude} lng=${cached.longitude} acc=${cached.accuracy}', name: 'MoveU.Loc');
          return cached;
        }
      } catch (e) {
        developer.log('[LocDiag] getLastKnownPosition Fused error: $e', name: 'MoveU.Loc');
      }
    }

    // 1) LocationManager 优先（国内无 GMS 是常态）
    try {
      final p = await Geolocator.getCurrentPosition(
        desiredAccuracy: desiredAccuracy,
        forceAndroidLocationManager: true,
      ).timeout(timeout);
      developer.log('[LocDiag] getCurrentPosition LM OK lat=${p.latitude} lng=${p.longitude} acc=${p.accuracy}', name: 'MoveU.Loc');
      return p;
    } catch (e) {
      developer.log('[LocDiag] getCurrentPosition LM failed: $e', name: 'MoveU.Loc');
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      // 2) Fused 兜底（仅限有 GMS 的设备），同样带超时防止静默挂死
      try {
        final p = await Geolocator.getCurrentPosition(
          desiredAccuracy: desiredAccuracy,
          forceAndroidLocationManager: false,
        ).timeout(timeout);
        developer.log('[LocDiag] getCurrentPosition Fused OK lat=${p.latitude} lng=${p.longitude} acc=${p.accuracy}', name: 'MoveU.Loc');
        return p;
      } catch (e) {
        developer.log('[LocDiag] getCurrentPosition Fused failed: $e', name: 'MoveU.Loc');
      }
    }
    developer.log('[LocDiag] all position acquisition paths failed, return null', name: 'MoveU.Loc');
    return null;
  }

  /// 等待一个满足精度要求的位置，timeoutSeconds 后返回最佳位置（GCJ02）。
  ///
  /// 优先使用 30 分钟内缓存的高质量定位，避免平板首次进入页面时
  /// 因 Fused Provider 返回缓存/网络粗定位而产生“偏移数公里”的错觉。
  static Future<({double lat, double lng, double? accuracy})?> waitForAccurateLocation({
    int timeoutSeconds = 12,
    double targetAccuracy = 60,
    bool useCachedFirst = true,
  }) async {
    final permOk = await _checkPermissions();
    developer.log('[LocDiag] waitForAccurateLocation permOk=$permOk targetAccuracy=$targetAccuracy', name: 'MoveU.Loc');
    if (!permOk) return null;

    // 1) 先尝试缓存，若精度已满足直接返回，极大提升首次进入体验
    if (useCachedFirst) {
      final cached = await getLastKnownLocation(maxAgeMinutes: 30);
      if (cached != null && cached.accuracy <= targetAccuracy) {
        return (lat: cached.lat, lng: cached.lng, accuracy: cached.accuracy);
      }
    }

    Position? bestPosition;
    final completer = Completer<Position?>();
    StreamSubscription<Position>? sub;

    void onPosition(Position position) {
      developer.log('[LocDiag] stream emit lat=${position.latitude} lng=${position.longitude} acc=${position.accuracy}', name: 'MoveU.Loc');
      if (bestPosition == null || (position.accuracy < bestPosition!.accuracy && position.accuracy > 0)) {
        bestPosition = position;
      }
      if (position.accuracy > 0 && position.accuracy <= targetAccuracy && !completer.isCompleted) {
        completer.complete(position);
      }
    }

    // 先启动超时定时器，再尝试立即获取
    Future.delayed(Duration(seconds: timeoutSeconds), () {
      if (!completer.isCompleted) {
        developer.log('[LocDiag] waitForAccurateLocation timeout, best=${bestPosition != null}', name: 'MoveU.Loc');
        completer.complete(bestPosition);
      }
    });

    try {
      final current = await _getPositionWithFallback(timeout: const Duration(seconds: 6));
      developer.log('[LocDiag] _getPositionWithFallback returned current=$current', name: 'MoveU.Loc');
      if (current != null) {
        onPosition(current);
        if (completer.isCompleted) {
          final p = await completer.future;
          if (p == null) return null;
          final gcj = CoordinateUtils.wgs84ToGcj02(p.latitude, p.longitude);
          return (lat: gcj.lat, lng: gcj.lng, accuracy: p.accuracy);
        }
      }
    } catch (e) {
      developer.log('[LocDiag] _getPositionWithFallback threw: $e', name: 'MoveU.Loc');
    }

    // 独立的定位流也使用 LocationManager 优先，防止 Fused 静默挂死。
    sub = Geolocator.getPositionStream(
      locationSettings: _getLocationSettings(forceLocationManager: true),
    ).listen(
      onPosition,
      onError: (e) {
        developer.log('[LocDiag] stream onError: $e', name: 'MoveU.Loc');
        if (!completer.isCompleted) completer.complete(bestPosition);
      },
    );
    developer.log('[LocDiag] positionStream subscribed, waiting...', name: 'MoveU.Loc');

    final result = await completer.future;
    await sub.cancel();
    if (result == null) {
      developer.log('[LocDiag] waitForAccurateLocation: result=null after wait', name: 'MoveU.Loc');
      return null;
    }
    developer.log('[LocDiag] waitForAccurateLocation: result lat=${result.latitude} lng=${result.longitude} acc=${result.accuracy}', name: 'MoveU.Loc');
    final gcj = CoordinateUtils.wgs84ToGcj02(result.latitude, result.longitude);
    return (lat: gcj.lat, lng: gcj.lng, accuracy: result.accuracy);
  }

  static Future<void> startTracking(int runId) async {
    // 幂等保护：同一 runId 的追踪已在进行时（例如页面被重复创建导致
    // startTracking 二次进入），直接返回。否则会清空 _pendingPoints、
    // 重置模拟位置，造成坐标回跳被服务端判为瞬移作弊。
    if (_isRunning && _currentRunId == runId) {
      debugPrint('[LocDiag] startTracking($runId) ignored: already tracking');
      return;
    }
    debugPrint('[LocDiag] startTracking($runId) prevRunId=$_currentRunId prevRunning=$_isRunning');
    _currentRunId = runId;
    _isRunning = true;
    _isPaused = false;
    _pendingPoints = [];
    _lastUploadTime = null;
    _smoothLat = null;
    _smoothLng = null;
    _lastSmoothedLat = null;
    _lastSmoothedLng = null;
    _lastAcceptedPointTime = null;
    _lastAcceptedPointAt = null;
    _uploadFailStreak = 0;
    uploadIssueNotifier.value = false;

    // 恢复已有里程，保证 RunPage 重建或后台运行后里程不会从 0 开始累加
    final session = await DbService.getActiveRunSession();
    if (session != null && session['run_id'] == runId) {
      _totalDistanceMeters = (session['distance_meters'] as num?)?.toDouble() ?? 0.0;
    } else {
      _totalDistanceMeters = 0;
    }
    distanceMetersNotifier.value = _totalDistanceMeters;

    _initNetworkListener();
    await _ensureLocationStream();

    // 模拟模式下自动开始沿预设路线移动。
    // 注意：不在此处 reset()——路线是闭合环路，恢复/重复进入时从当前位置续接；
    // 全新一次跑步的起点由上一轮 stopTracking 后的自然状态保证（App 重启则单例归零）。
    if (_simulationEnabled) {
      LocationSimulationService().start(speedKmh: 9.0);
    } else {
      // 真实跑步期间采集步频，用于服务端校验骑行/电动车代跑
      StepCounterService.start();
    }
  }

  static void _initNetworkListener() {
    // 每次开始跑步都重新启动心跳，确保网络状态实时更新
    _connectivity.startHeartbeat(intervalSeconds: 10);

    if (!_networkListenerAdded) {
      _networkListenerAdded = true;
      networkStateNotifier.value = _connectivity.stateNotifier.value;
      _connectivity.stateNotifier.addListener(() {
        final state = _connectivity.stateNotifier.value;
        networkStateNotifier.value = state;
        if (state == NetworkState.online) {
          if (_isRunning && !_isPaused && _currentRunId != null) {
            _tryUploadPoints(force: true);
          }
          // 网络恢复后自动尝试提交待结束的跑步记录
          retryPendingEndRuns();
        }
      });
    }
  }

  static void pauseTracking() {
    _isPaused = true;
    // 暂停时停止计步与模拟移动，避免用户在暂停期间继续积累数据
    StepCounterService.stop();
    if (_simulationEnabled) {
      LocationSimulationService().stop();
    }
  }

  static void resumeTracking() {
    _isPaused = false;
    if (!_simulationEnabled) {
      StepCounterService.start();
    }
    // 恢复时若模拟模式启用且尚未移动，重新启动模拟路线。
    if (_simulationEnabled && !LocationSimulationService().isRunning) {
      LocationSimulationService().start(speedKmh: 9.0);
    }
  }

  static void _tryUploadPoints({bool force = false}) {
    if (_pendingPoints.isEmpty || _uploading) return;
    final now = DateTime.now();
    // 15 秒内最多发起一次上传（force 除外）。上次上传失败时也要节流，
    // 否则待传点位越积越多，会变成每个点位触发一次请求的“重试风暴”。
    if (!force &&
        _lastUploadTime != null &&
        now.difference(_lastUploadTime!).inSeconds < 15) {
      return;
    }
    _uploadPoints();
  }

  /// 连续上传失败达到 3 次时提示页面显示同步异常，恢复成功后自动清除
  static void _noteUploadFailure() {
    _uploadFailStreak++;
    if (_uploadFailStreak >= 3) uploadIssueNotifier.value = true;
  }

  /// 距离最近一次有效定位的秒数，用于判断 GPS 是否长时间无有效点
  static int get secondsSinceLastFix {
    final t = _lastAcceptedPointAt;
    if (t == null) return 0;
    return DateTime.now().difference(t).inSeconds;
  }

  /// 判断是否为服务端明确作废/结束记录的终态错误（重试无意义）。
  static bool _isTerminalRunError(String message) {
    return message.contains('已作废') ||
        message.contains('已结束') ||
        message.contains('记录不存在');
  }

  /// 去掉 Exception 前缀，得到可直接展示给用户的原因。
  static String _cleanMessage(Object error) {
    return error.toString().replaceFirst('Exception: ', '');
  }

  static Future<void> _uploadPoints() async {
    if (_pendingPoints.isEmpty || _currentRunId == null) return;
    // 同一批次只允许一个请求在途：点位到达阈值、网络恢复、结束跑步可能同时触发，
    // 若无此保护会把同一快照重复上传，服务端按重复点累计里程与可疑度。
    if (_uploading) return;
    _uploading = true;

    final pointsToUpload = List<LocationPoint>.from(_pendingPoints);
    final runId = _currentRunId!;
    // 无论成功与否都记录本次尝试时间，配合节流避免失败时每个点位触发一次请求
    _lastUploadTime = DateTime.now();
    try {
      await ApiService.uploadPoints(runId, pointsToUpload);
      _pendingPoints.removeWhere(pointsToUpload.contains);
      networkStateNotifier.value = NetworkState.online;
      _uploadFailStreak = 0;
      uploadIssueNotifier.value = false;
      // 标记本地点位为已上传，离线补传时只提交剩余点位，避免重复入库
      try {
        await DbService.markLocationPointsUploaded(
          runId,
          pointsToUpload.map((p) => p.locTime).toList(),
        );
      } catch (_) {}
    } on SocketException catch (e) {
      // 网络状态统一由心跳探测判定，避免偶发请求失败把界面误切成“已离线”
      developer.log('[Loc] uploadPoints socket error: $e', name: 'MoveU.Loc');
      _noteUploadFailure();
    } on TimeoutException catch (e) {
      developer.log('[Loc] uploadPoints timeout: $e', name: 'MoveU.Loc');
      _noteUploadFailure();
    } on HandshakeException catch (e) {
      developer.log('[Loc] uploadPoints handshake error: $e', name: 'MoveU.Loc');
      _noteUploadFailure();
    } catch (e) {
      final message = _cleanMessage(e);
      developer.log('[Loc] uploadPoints failed: $message', name: 'MoveU.Loc');
      // 服务端已作废/结束本次记录：继续重试没有意义，通知页面停止并说明原因
      if (_isTerminalRunError(message)) {
        _pendingPoints.clear();
        _isRunning = false;
        _connectivity.stopHeartbeat();
        final handler = onRunInvalidated;
        onRunInvalidated = null;
        handler?.call(message);
      } else {
        _noteUploadFailure();
      }
    } finally {
      _uploading = false;
      // 在途期间新到的点位若已满足批量条件，立即续传
      if (_pendingPoints.isNotEmpty && _currentRunId != null) {
        _tryUploadPoints();
      }
    }
  }

  static Future<void> stopTracking() async {
    _isRunning = false;
    StepCounterService.stop();
    await _uploadPoints();
    _currentRunId = null;
    _connectivity.stopHeartbeat();
    if (_simulationEnabled) {
      LocationSimulationService().stop();
    }
  }

  static Future<void> disposeLocationStream() async {
    await _locationSubscription?.cancel();
    _locationSubscription = null;
    await _simSubscription?.cancel();
    _simSubscription = null;
    _locationListeners.clear();
    _smoothLat = null;
    _smoothLng = null;
    _connectivity.stopHeartbeat();
    LocationSimulationService().dispose();
  }

  static Future<void> uploadPendingPoints(int runId) async {
    // 只补传尚未成功上传的点位，避免把跑步过程中已上传的点重复提交
    final points = await DbService.getUnuploadedLocationPoints(runId);
    if (points.isEmpty) return;
    await ApiService.uploadPoints(runId, points);
    await DbService.markLocationPointsUploaded(
      runId,
      points.map((p) => p.locTime).toList(),
    );
  }

  /// 检查并提交本地缓存的“待结束”跑步记录。
  /// 通常在应用启动或网络恢复时调用。
  static Future<int> retryPendingEndRuns() async {
    final pending = await DbService.getPendingEndRuns();
    int successCount = 0;
    for (final row in pending) {
      final runId = row['run_id'] as int;
      try {
        await uploadPendingPoints(runId);
        await ApiService.endRun(runId);
        await DbService.clearRunSession(runId);
        successCount++;
      } catch (e) {
        // 记录已被服务端作废/结束属于终态，清掉本地待补传数据，避免每次启动无限重试
        if (_isTerminalRunError(_cleanMessage(e))) {
          await DbService.clearRunSession(runId);
        }
      }
    }
    return successCount;
  }

  static Future<void> feedbackLight() async {
    try {
      await HapticFeedback.lightImpact();
    } catch (_) {}
  }

  static Future<void> feedbackMedium() async {
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }
}
