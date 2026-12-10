import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:latlong2/latlong.dart';

/// 模拟跑步路线生成服务。
///
/// 仅在开发/测试环境使用，方便在无真机或室内场景下完整验证跑步流程：
/// 开始跑步 → 实时画轨迹 → 上传点位 → 结束跑步 → 记录详情回放轨迹。
///
/// 提供的坐标为 WGS84，与真实 GPS 一致；LocationService 会按正常流程将其转换为 GCJ02。
class LocationSimulationService {
  static final LocationSimulationService _instance = LocationSimulationService._internal();
  factory LocationSimulationService() => _instance;
  LocationSimulationService._internal();

  Timer? _timer;
  bool _isRunning = false;
  int _tickCount = 0;

  /// 当前位置状态（暂停/恢复时保留，避免恢复后从路线起点回跳触发服务端瞬移检测）
  int _currentSegment = 0;
  double _progressInSegment = 0.0;

  /// 当前是否在模拟中
  bool get isRunning => _isRunning;

  /// 将位置重置回路线起点。仅在开始一次全新跑步时调用；
  /// 暂停恢复不应调用，否则会产生坐标回跳被后端判为瞬移作弊。
  void reset() {
    _currentSegment = 0;
    _progressInSegment = 0.0;
  }

  /// 默认测试路线：在 school 1 围栏（服务端 fence:school:1，沈阳理工大学一带，
  /// 经度 123.442~123.523、纬度 41.648~41.699）内绕圈，约 1.0 km/圈。
  /// 坐标为 WGS84，LocationService 会转换为 GCJ02 后展示与上传。
  /// 路线四角均位于围栏多边形内部，可稳定通过后端围栏校验。
  static final List<LatLng> defaultRoute = _buildSmoothRoute([
    const LatLng(41.670270, 123.468080),
    const LatLng(41.670270, 123.471080),
    const LatLng(41.672530, 123.471080),
    const LatLng(41.672530, 123.468080),
    const LatLng(41.670270, 123.468080),
  ], segmentCount: 8);

  final _positionController = StreamController<SimPosition>.broadcast();
  Stream<SimPosition> get positionStream => _positionController.stream;

  final Random _rng = Random();
  int _nextTickMs = 1000;
  DateTime _lastEmitTime = DateTime.now();

  /// 开始沿 [route] 以 [speedKmh] 匀速模拟移动。
  ///
  /// 更新间隔带毫秒级抖动（900~1400ms），并以约 20% 概率出现 3~5 秒的
  /// 长间隔，模拟真实 GPS 的系统调度抖动与偶发信号丢失。若间隔严格 1 秒等距，
  /// 会被服务端 MockLocationDetector 判为"采样间隔严格等距"，跨批次累计可疑度
  /// 达到阈值后整条跑步记录会被作废为"模拟定位"。
  void start({
    List<LatLng>? route,
    double speedKmh = 9.0,
    int tickIntervalMs = 1000,
  }) {
    if (_isRunning) {
      // 已在运行则不重复创建 Timer，避免多个定时器叠加导致位置加速前进。
      developer.log('[Sim] start ignored, already running', name: 'MoveU.Sim');
      return;
    }
    final path = route ?? defaultRoute;
    if (path.length < 2) return;

    _timer?.cancel();
    _isRunning = true;
    developer.log('[Sim] start speedKmh=$speedKmh tickIntervalMs=$tickIntervalMs pathLen=${path.length} seg=$_currentSegment prog=$_progressInSegment', name: 'MoveU.Sim');
    // ignore: avoid_print
    print('[SimDiag] start speedKmh=$speedKmh tick=$tickIntervalMs seg=$_currentSegment prog=$_progressInSegment\n${StackTrace.current}');
    _tickCount = 0;
    _lastEmitTime = DateTime.now();
    _scheduleTick(path, speedKmh);
  }

  void _scheduleTick(List<LatLng> path, double speedKmh) {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: _nextTickMs), () {
      if (!_isRunning) {
        stop();
        return;
      }
      _tickOnce(path, speedKmh);
      if (_isRunning) _scheduleTick(path, speedKmh);
    });
  }

  void _tickOnce(List<LatLng> path, double speedKmh) {
    const distance = Distance();
    final now = DateTime.now();
    final elapsedMs = now.difference(_lastEmitTime).inMilliseconds;
    _lastEmitTime = now;

    // 下一次间隔：约 20% 概率为 3~5 秒的长间隔（模拟 GPS 调度抖动/信号丢失，
    // 保证每 30 点批次几乎必然出现非 1~2 秒间隔），其余在 900~1400ms 之间随机。
    _nextTickMs = _rng.nextDouble() < 0.2
        ? 3000 + _rng.nextInt(2000)
        : 900 + _rng.nextInt(500);

    // path 首尾点重合（闭合折线），循环时排除最后一个重复点，避免产生零长跳变。
    final segmentCount = path.length > 1 ? path.length - 1 : path.length;
    var from = path[_currentSegment % segmentCount];
    var to = path[(_currentSegment + 1) % segmentCount];
    var segmentLength = distance.as(LengthUnit.Meter, from, to);
    // 按真实耗时推进距离；限制单次移动不超过 10 米，
    // 避免后端瞬移检测（12.5 m/s）误判。默认 9 km/h 约 2.5 m/秒，不会触及上限。
    final stepLength = min(
      speedKmh * 1000 / 3600 * (elapsedMs / 1000),
      10.0,
    );

    _progressInSegment += stepLength;
    // 跨段时必须用"新段"的 from/to/长度重新插值。
    // 否则剩余进度会被应用到刚结束的段起点上，产生约一整段长度的坐标回跳，
    // 被后端瞬移检测（12.5 m/s）判为作弊而作废整条记录。
    while (_progressInSegment >= segmentLength) {
      _progressInSegment -= segmentLength;
      _currentSegment = (_currentSegment + 1) % segmentCount;
      from = path[_currentSegment % segmentCount];
      to = path[(_currentSegment + 1) % segmentCount];
      segmentLength = distance.as(LengthUnit.Meter, from, to);
    }

    final t = segmentLength > 0 ? _progressInSegment / segmentLength : 0.0;
    final lat = from.latitude + (to.latitude - from.latitude) * t;
    final lng = from.longitude + (to.longitude - from.longitude) * t;

    // 给速度加轻微波动，更接近真实 GPS
    final jitter = (_rng.nextDouble() - 0.5) * 0.4;
    _tickCount++;
    // ignore: avoid_print
    print('[SimDiag] tick#$_tickCount hash=${identityHashCode(this)} seg=$_currentSegment prog=${_progressInSegment.toStringAsFixed(2)} lng=${lng.toStringAsFixed(6)} gap=${elapsedMs}ms');
    _emit(LatLng(lat, lng), speedKmh + jitter);
  }

  void _emit(LatLng point, double speedKmh) {
    if (_positionController.isClosed) return;
    developer.log('[Sim] emit ${DateTime.now().millisecondsSinceEpoch} lat=${point.latitude.toStringAsFixed(6)} lng=${point.longitude.toStringAsFixed(6)} speedKmh=${speedKmh.toStringAsFixed(2)}', name: 'MoveU.Sim');
    _positionController.add(SimPosition(
      latitude: point.latitude,
      longitude: point.longitude,
      speedMps: speedKmh / 3.6,
      accuracy: 5.0 + Random().nextDouble() * 5.0,
    ));
  }

  void stop() {
    _isRunning = false;
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    stop();
    if (!_positionController.isClosed) {
      _positionController.close();
    }
  }

  /// 将关键点插值成更平滑的折线，避免转弯过于生硬。
  static List<LatLng> _buildSmoothRoute(List<LatLng> keyPoints, {int segmentCount = 5}) {
    if (keyPoints.length < 2) return keyPoints;
    final result = <LatLng>[];
    for (int i = 0; i < keyPoints.length - 1; i++) {
      final from = keyPoints[i];
      final to = keyPoints[i + 1];
      for (int j = 0; j < segmentCount; j++) {
        final t = j / segmentCount;
        result.add(LatLng(
          from.latitude + (to.latitude - from.latitude) * t,
          from.longitude + (to.longitude - from.longitude) * t,
        ));
      }
    }
    result.add(keyPoints.last);
    return result;
  }
}

class SimPosition {
  final double latitude;
  final double longitude;
  final double speedMps;
  final double accuracy;

  SimPosition({
    required this.latitude,
    required this.longitude,
    required this.speedMps,
    required this.accuracy,
  });
}
