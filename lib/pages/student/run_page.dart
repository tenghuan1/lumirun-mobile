import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/utils/coordinate_utils.dart';
import 'package:smart_run_mobile/utils/jwt_helper.dart';
import 'package:smart_run_mobile/services/student/app_state_service.dart';
import 'package:smart_run_mobile/services/student/db_service.dart';
import 'package:smart_run_mobile/services/student/location_service.dart';
import 'package:smart_run_mobile/services/student/face_service.dart';
import 'package:smart_run_mobile/pages/student/main_page.dart';
import 'package:smart_run_mobile/pages/student/run_result_page.dart';
import 'package:smart_run_mobile/services/student/foreground_service.dart';
import 'package:smart_run_mobile/services/student/live_activity_service.dart';
import 'package:smart_run_mobile/services/student/connectivity_service.dart';
import 'package:smart_run_mobile/models/student/run.dart';
import 'package:smart_run_mobile/widgets/app_dialog.dart';
import 'package:smart_run_mobile/widgets/face_camera_widget.dart';
import 'package:smart_run_mobile/widgets/map_attribution.dart';
import 'package:smart_run_mobile/widgets/map_tile_layer.dart';
import 'package:smart_run_mobile/widgets/speed_gradient_polyline.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

class RunPage extends StatefulWidget {
  /// 异常退出后恢复跑步会话的 ID。
  final int? recoverRunId;

  /// 是否跳过恢复确认弹窗（例如从首页“正在跑步”信息栏进入时直接恢复）。
  final bool skipRecoveryConfirm;

  const RunPage({super.key, this.recoverRunId, this.skipRecoveryConfirm = false});

  @override
  State<RunPage> createState() => _RunPageState();
}

class _RunPageState extends State<RunPage> with WidgetsBindingObserver {
  bool _isRunning = false;
  bool _isPaused = false;
  bool _isStarting = false;
  RunRecord? _currentRun;
  RunConfig? _runConfig;
  int _faceCheckCountdown = 0;
  bool _isFaceChecking = false;
  /// 本次跑步是否需要人脸核验：免测期学生、未同意人脸授权或未录入人脸的学生跳过核验（#2 合规替代）。
  bool _faceCheckEnabled = true;
  /// 是否因人脸核验失败而暂停，恢复前必须先重新核验。
  bool _isPausedByFaceCheck = false;
  /// 连续人脸核验失败次数，达到阈值后自动标记记录异常并退出。
  int _consecutiveFaceFailures = 0;
  /// 应用是否处于前台。后台（锁屏/桌面）时人脸核验改为语音提醒，回前台立即弹窗。
  bool _appInForeground = true;
  /// 后台期间人脸核验是否待处理。
  bool _faceCheckPending = false;
  /// 上一次后台人脸语音提醒时间，控制提醒节奏。
  DateTime? _lastFaceRemindAt;
  /// 后台人脸核验的提醒次数，达到阈值后转人工复核，避免直接作废。
  int _faceCheckRemindCount = 0;
  /// 已播报过的 10 分钟里程碑数。
  int _lastAnnouncedMin = 0;
  /// 已播报过的整公里里程碑数。
  int _lastAnnouncedKm = 0;
  Timer? _countdownTimer;
  Timer? _uiTimer;

  /// 时长计算基准：以本次开始计时的系统时刻为锚点，用时间差推算，
  /// 避免锁屏/Doze 时 Timer 被系统节流导致显示的时长偏少。
  DateTime? _elapsedBaseAt;
  int _elapsedBaseValue = 0;

  /// 倒计时期间并行发起的开始跑步请求。
  /// 3-2-1 播报本身约 3.7 秒，足够覆盖接口耗时，倒计时结束后直接取结果，
  /// 避免"倒计时说完了界面还在等接口"进入跑步状态的延迟。
  Future<RunRecord>? _startRunFuture;

  // ValueNotifiers 用于高频更新，避免整页（含地图瓦片层）重建
  final ValueNotifier<LatLng?> _locationNotifier = ValueNotifier(null);
  final ValueNotifier<List<SpeedPoint>> _trackNotifier = ValueNotifier([]);
  final ValueNotifier<double> _distanceNotifier = ValueNotifier(0);
  final ValueNotifier<double> _speedNotifier = ValueNotifier(0);
  final ValueNotifier<int> _elapsedNotifier = ValueNotifier(0);
  final ValueNotifier<double> _holdProgressNotifier = ValueNotifier(0);
  final ValueNotifier<double?> _accuracyNotifier = ValueNotifier(null);
  final ValueNotifier<bool> _locatingNotifier = ValueNotifier(true);
  /// GPS 长时间无有效定位，用于顶部提示
  final ValueNotifier<bool> _gpsWeakNotifier = ValueNotifier(false);
  final ValueNotifier<DateTime> _userInteractionNotifier = ValueNotifier(DateTime(2000));

  final MapController _mapController = MapController();
  final GlobalKey _mapKey = GlobalKey();
  final Distance _distanceCalc = const Distance();
  final FlutterTts _flutterTts = FlutterTts();
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _audioAvailable = false;
  Timer? _holdTimer;
  DateTime? _lastMapMove;
  /// 用于人脸核验间隔随机化，避免固定节奏被代跑者预判
  final Random _random = Random();

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);
  Color get _fieldColor => _isDark ? Colors.white10 : const Color(0xFFF5F6FA);

  /// 地图首次渲染前的默认中心，优先使用上次缓存定位，避免显示在海洋上
  LatLng _initialMapCenter = const LatLng(39.9042, 116.4074); // 北京

  /// 当前学生归属学校（多租户），登录时写入本地；未登录态默认 1（老数据兼容）
  int _schoolId = 1;

  /// 学校围栏多边形（纬度在前，flutter_map 使用 LatLng(lat,lng)）
  List<LatLng> _fencePolygon = [];
  /// 当前位置是否在学校围栏内（未配置围栏时始终为 true）
  bool _insideFence = true;
  /// 每公里分段配速：[{km, seconds}]
  final List<Map<String, dynamic>> _kmSplits = [];
  int _lastSplitKm = 0;
  int _lastSplitElapsed = 0;
  /// 语音播报开关，可在「我的-跑步语音播报」关闭
  bool _voiceEnabled = true;
  static const String _keyVoice = 'run_voice_enabled';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 服务端判定跑步作废/结束时，由定位服务回调本页停止跑步并提示原因
    LocationService.onRunInvalidated = _handleRunInvalidated;
    // 监听通知栏「需要人脸核验」点击，直达核验流程
    ForegroundService.init(onFaceCheckRequest: _handleNotificationFaceCheck);
    _initAudio();
    _loadVoicePref();
    // 学校 ID 以 token 内 claim 为权威（自动登录/覆盖安装无需重新登录），
    // 其次本地缓存，最后回落 1（老数据兼容）
    final token = ApiService.getToken();
    final tokenSid = token != null ? JwtHelper.getSchoolId(token) : null;
    if (tokenSid != null && tokenSid > 0) {
      _schoolId = tokenSid;
      AppStateService.setSchoolId(tokenSid);
      _loadRunConfig();
    } else {
      (AppStateService.getSchoolId()).then((sid) => _schoolId = sid ?? 1)
          .whenComplete(_loadRunConfig);
    }
    _initMapCenterAndLocation();
    _tryRecoverRun();
    // 提前启动网络状态监听，避免右上角一直卡在“同步中”
    LocationService.startNetworkCheck();
    // 调试/测试阶段自动启用模拟定位，避免模拟器无 GPS 导致无法开始跑步
    // release 构建时 kDebugMode 为 false，不会自动启用模拟定位
    if (kDebugMode) {
      LocationService.enableSimulation();
    }
  }

  Future<void> _initMapCenterAndLocation() async {
    // 优先使用缓存定位作为地图初始中心，减少平板首次打开时的位置偏差感
    final cached = await LocationService.getLastKnownLocation(maxAgeMinutes: 30);
    if (cached != null && mounted) {
      _initialMapCenter = CoordinateUtils.gcj02ToLatLng(cached.lat, cached.lng);
      _locationNotifier.value = _initialMapCenter;
      _accuracyNotifier.value = cached.accuracy;
      setState(() {});
    }
    await _initLocation();
  }

  Future<void> _tryRecoverRun() async {
    final recoverId = widget.recoverRunId;
    if (recoverId == null) return;
    final session = await DbService.getActiveRunSession();
    if (session == null || session['run_id'] != recoverId) {
      await AppStateService.clearLastRoute();
      await AppStateService.clearLastRunId();
      return;
    }

    if (!widget.skipRecoveryConfirm) {
      final shouldRecover = await _showRecoveryConfirmDialog(recoverId);
      if (!shouldRecover) {
        await DbService.clearRunSession(recoverId);
        await AppStateService.clearLastRoute();
        await AppStateService.clearLastRunId();
        // 若异常退出前台服务被系统拉起，放弃记录时一并停止，避免空跑通知
        await ForegroundService.stopRun();
        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const StudentMainPage()),
          );
        }
        return;
      }
    }

    try {
      _currentRun = RunRecord(
        id: recoverId,
        studentId: 0,
        startTime: session['start_time'] ?? DateTime.now().toIso8601String(),
        runStatus: 0,
      );
      _isRunning = true;
      await _resolveFaceCheckPolicy();

      // 根据本地会话状态决定是否恢复为“正在跑步”。
      // 若用户只是返回主页/锁屏/切换 App，会话状态为 0，回到跑步页应自动继续。
      // 若因人脸核验失败暂停，会话状态为 2，仍需先完成核验。
      final sessionStatus = session['status'] as int? ?? 1;
      _isPaused = sessionStatus != 0;
      _isPausedByFaceCheck = sessionStatus == 2;

      // 恢复时长：按上次保存时间 + 距上次保存的经过时间，确保后台时间也被计入。
      _distanceNotifier.value = (session['distance_meters'] ?? 0) / 1000.0;
      _elapsedNotifier.value = session['elapsed_seconds'] ?? 0;
      await _syncElapsedFromSession();

      // 恢复已缓存轨迹
      final points = await DbService.getLocationPoints(recoverId);
      _trackNotifier.value = points.map((p) => SpeedPoint(
        point: LatLng(p.latitude, p.longitude),
        speed: p.speed,
        time: DateTime.tryParse(p.locTime) ?? DateTime.now(),
      )).toList();

      LocationService.setSegmentSpeedLimitKmh(_runConfig?.speedMax);
      await LocationService.startTracking(_currentRun!.id);
      if (_isPaused) {        LocationService.pauseTracking();
      } else {
        _startTimers();
      }
      await _requestNotificationPermission();
      await ForegroundService.startRun();
      _updateForegroundNotification();
      EasyLoading.showSuccess(_isPaused ? '已恢复上次跑步，请点击继续' : '已恢复跑步');
    } catch (e) {
      EasyLoading.showError('恢复跑步失败: $e');
    }
    if (mounted) setState(() {});
  }

  Future<bool> _showRecoveryConfirmDialog(int runId) async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AppDialog(
        title: '恢复上次跑步',
        message: '检测到您上次跑步异常退出，是否继续？',
        actions: [
          appDialogActionRow([
            appDialogButton(
              context,
              '放弃记录',
              style: AppDialogActionStyle.ghost,
              onTap: () => Navigator.of(context).pop(false),
            ),
            appDialogButton(
              context,
              '继续跑步',
              style: AppDialogActionStyle.primary,
              onTap: () => Navigator.of(context).pop(true),
            ),
          ]),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _initAudio() async {
    try {
      await _flutterTts.setLanguage('zh-CN');
      await _flutterTts.setSpeechRate(0.45);
      await _flutterTts.setVolume(1.0);
      await _flutterTts.setPitch(1.0);
    } catch (_) {}

    try {
      await _audioPlayer.setSource(AssetSource('audio/count_3.wav'));
      await _audioPlayer.setReleaseMode(ReleaseMode.stop);
      _audioAvailable = true;
    } catch (_) {
      _audioAvailable = false;
    }
  }

  Future<void> _fetchRunConfig() async {
    try {
      _runConfig = await ApiService.getRunConfig(_schoolId);
    } catch (_) {
      final schoolConfig = await ApiService.getSchoolConfig(_schoolId);
      _runConfig = schoolConfig.runConfig;
    }
    // 围栏用于地图可视化与"是否在校内"提示，加载失败不影响跑步
    try {
      final schoolConfig = await ApiService.getSchoolConfig(_schoolId);
      _fencePolygon = _parseFencePolygon(schoolConfig.fenceJson);
      if (_fencePolygon.length >= 3 && _locationNotifier.value != null) {
        _insideFence = _isPointInFence(_locationNotifier.value!);
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _loadVoicePref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _voiceEnabled = prefs.getBool(_keyVoice) ?? true;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  /// 跑步中切换语音播报，并持久化到本地，供「我的」页面共用同一开关。
  Future<void> _toggleVoice() async {
    final next = !_voiceEnabled;
    if (mounted) setState(() => _voiceEnabled = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyVoice, next);
    } catch (_) {}
  }

  /// 解析 GeoJSON 围栏：coordinates[0] 为 [lng, lat] 数组
  List<LatLng> _parseFencePolygon(String? fenceJson) {
    if (fenceJson == null || fenceJson.isEmpty) return const [];
    try {
      final json = jsonDecode(fenceJson) as Map<String, dynamic>;
      final coords = json['coordinates'];
      if (coords is! List || coords.isEmpty) return const [];
      final ring = coords[0];
      if (ring is! List) return const [];
      final points = <LatLng>[];
      for (final p in ring) {
        if (p is List && p.length >= 2) {
          final lng = (p[0] as num).toDouble();
          final lat = (p[1] as num).toDouble();
          points.add(LatLng(lat, lng));
        }
      }
      return points;
    } catch (_) {
      return const [];
    }
  }

  /// 射线法判断点是否在多边形内
  bool _isPointInFence(LatLng p) {
    if (_fencePolygon.length < 3) return true;
    bool inside = false;
    final x = p.longitude;
    final y = p.latitude;
    for (int i = 0, j = _fencePolygon.length - 1; i < _fencePolygon.length; j = i++) {
      final xi = _fencePolygon[i].longitude, yi = _fencePolygon[i].latitude;
      final xj = _fencePolygon[j].longitude, yj = _fencePolygon[j].latitude;
      if (((yi > y) != (yj > y)) && (x < (xj - xi) * (y - yi) / (yj - yi) + xi)) {
        inside = !inside;
      }
    }
    return inside;
  }

  Future<void> _loadRunConfig() async {
    try {
      await _fetchRunConfig();
    } catch (_) {}
  }

  Future<void> _initLocation() async {
    final hasPermission = await LocationService.checkPermissions();
    if (!hasPermission) {
      _locatingNotifier.value = false;
      return;
    }

    // 先订阅定位流，确保后续位置能立即收到
    LocationService.addLocationListener(_onLocation);
    LocationService.distanceMetersNotifier.addListener(_onDistanceChanged);

    // 若已有缓存定位，则不再长时间等待，缩短为 10 秒快速补充精度
    final alreadyHasLocation = _locationNotifier.value != null;
    final position = await LocationService.waitForAccurateLocation(
      timeoutSeconds: alreadyHasLocation ? 8 : 15,
        targetAccuracy: 200, // 放宽到 200m，基站定位精度也能满足
    );

    if (position != null && mounted) {
      final latLng = LatLng(position.lat, position.lng);
      _locationNotifier.value = latLng;
      _accuracyNotifier.value = position.accuracy;
      _locatingNotifier.value = false;
      _moveMapTo(latLng, zoom: 17);
    } else if (mounted) {
      // 未拿到可用位置时，仍保留定位中遮罩，让用户可选择“先查看地图”
      // 定位流仍在后台工作，收到更好位置后会自动更新
      _accuracyNotifier.value = null;
    }
  }

  DateTime? _lastSessionSaveTime;

  /// 由 LocationService 统一维护累计里程，避免 RunPage 与 LocationService 重复累加导致里程翻倍。
  void _onDistanceChanged() {
    final km = LocationService.distanceMetersNotifier.value / 1000.0;
    _distanceNotifier.value = km;
    // 整公里分段配速：按当前已用时间与前一分段的时间差计算
    if (_isRunning && !_isPaused) {
      final done = km.floor();
      if (done > _lastSplitKm) {
        final elapsed = _elapsedNotifier.value;
        final seg = elapsed - _lastSplitElapsed;
        if (seg > 0) {
          _kmSplits.add({'km': done, 'seconds': seg});
          _lastSplitKm = done;
          _lastSplitElapsed = elapsed;
          if (_voiceEnabled) {
            _speak('已完成 $done 公里');
          }
          if (mounted) setState(() {});
        }
      }
    }
  }

  void _onLocation(double lat, double lng, double? speed, double? accuracy) {
    if (lat == 0 && lng == 0) return;

    final newPoint = LatLng(lat, lng);

    _locationNotifier.value = newPoint;
    _accuracyNotifier.value = accuracy;
    _speedNotifier.value = (speed ?? 0) * 3.6;
    _locatingNotifier.value = false;

    // 围栏内外提示：仅在学校已配置围栏时计算，跨越边界才触发重建
    if (_fencePolygon.length >= 3) {
      final inside = _isPointInFence(newPoint);
      if (inside != _insideFence && mounted) {
        setState(() => _insideFence = inside);
      }
    }

    if (_isRunning && !_isPaused) {
      final track = List<SpeedPoint>.from(_trackNotifier.value);
      track.add(SpeedPoint(point: newPoint, speed: speed, time: DateTime.now()));
      _trackNotifier.value = track;

      // 每 10 秒或距离明显变化时，异步持久化会话状态
      final now = DateTime.now();
      if (_lastSessionSaveTime == null || now.difference(_lastSessionSaveTime!).inSeconds >= 10) {
        _lastSessionSaveTime = now;
        _saveRunSessionAsync();
      }
    }

    _moveMapToCurrent();
  }

  Future<void> _saveRunSessionAsync() async {
    if (_currentRun == null) return;
    try {
      final loc = _locationNotifier.value;
      await DbService.saveRunSession(
        runId: _currentRun!.id,
        status: _isPaused ? 1 : 0,
        startTime: _currentRun!.startTime,
        elapsedSeconds: _elapsedNotifier.value,
        distanceMeters: _distanceNotifier.value * 1000,
        lastLatitude: loc?.latitude,
        lastLongitude: loc?.longitude,
      );
      // 同步刷新前台通知，保证锁屏/后台期间通知栏里程、时长不过时
      _updateForegroundNotification();
    } catch (_) {
      // 持久化失败不影响主流程
    }
  }

  void _moveMapToCurrent() {
    final current = _locationNotifier.value;
    if (current == null) return;

    // 用户正在手动拖动/缩放地图时，暂停自动跟随，避免冲突和卡顿
    if (DateTime.now().difference(_userInteractionNotifier.value).inSeconds < 8) return;

    final now = DateTime.now();
    final track = _trackNotifier.value;
    final bool shouldMove = _lastMapMove == null ||
        now.difference(_lastMapMove!).inSeconds >= 5 ||
        (track.length > 1 &&
            _distanceCalc.as(LengthUnit.Meter, track[track.length - 2].point, current) > 80);
    if (!shouldMove) return;
    _lastMapMove = now;
    _moveMapTo(current, zoom: _mapController.camera.zoom < 15 ? 17 : null);
  }

  void _moveMapTo(LatLng target, {double? zoom}) {
    try {
      // 入参是业务坐标（GCJ02），地图瓦片为天地图（WGS84），移动前必须反算
      _mapController.move(
        CoordinateUtils.gcj02ToLatLng(target.latitude, target.longitude),
        zoom ?? _mapController.camera.zoom,
      );
    } catch (_) {}
  }

  Future<void> _recenter() async {
    HapticFeedback.lightImpact();
    _userInteractionNotifier.value = DateTime(2000);
    final loc = _locationNotifier.value;
    if (loc != null) {
      _moveMapTo(loc, zoom: 18);
    } else {
      _locatingNotifier.value = true;
      final position = await LocationService.waitForAccurateLocation(
        timeoutSeconds: 10,
        targetAccuracy: 25,
      );
      if (position != null && mounted) {
        final latLng = LatLng(position.lat, position.lng);
        _locationNotifier.value = latLng;
        _accuracyNotifier.value = position.accuracy;
        _moveMapTo(latLng, zoom: 18);
      }
      _locatingNotifier.value = false;
    }
  }

  Future<void> _onStartPressed() async {
    final hasPermission = await LocationService.checkPermissions();
    if (!hasPermission) {
      EasyLoading.showError('请先开启定位权限');
      return;
    }

    if (_locationNotifier.value == null) {
      EasyLoading.showError('定位中，请稍后再试');
      return;
    }

    final accuracy = _accuracyNotifier.value;
    if (accuracy != null && accuracy > 150) {
      EasyLoading.showToast('当前定位精度较差，建议到开阔地带再开始');
    }

    if (_runConfig == null) {
      try {
        await _fetchRunConfig();
      } catch (e) {
        EasyLoading.showError('跑步配置加载失败: $e');
        return;
      }
    }

    // 跑前自检放在倒计时之前，避免倒计时结束后才弹窗打断
    if (!await _preRunCheck()) return;
    await _startRunFlow();
  }

  Future<void> _startRunFlow() async {
    // 点开始后立即震动一次，避免完全静默让人误以为没点到
    LocationService.feedbackLight();
    setState(() => _isStarting = true);
    // 立即发起开始跑步请求，同时继续绘制地图——请求期间叠加一个简单 loading，
    // 避免用户以为"点了按钮没反应"；请求到达后直接切换到跑步状态。
    _startRunFuture = _prepareStartRun()..ignore();
    try {
      await _startRun();
    } catch (_) {
      // _startRun 内部已经处理了弹窗重试，这里不需要再次弹窗
    } finally {
      if (mounted) setState(() => _isStarting = false);
    }
  }

  /// 倒计时期间预热：完成人脸核验策略判定并创建跑步记录。
  Future<RunRecord> _prepareStartRun() async {
    await _resolveFaceCheckPolicy();
    return ApiService.startRun(_schoolId);
  }

  Future<void> _speak(String text) async {
    final asset = _countdownAsset(text);
    if (_audioAvailable && asset != null) {
      try {
        await _audioPlayer.stop();
        await _audioPlayer.play(AssetSource(asset));
        return;
      } catch (_) {}
    }
    if (!_voiceEnabled) return;
    try {
      await _flutterTts.speak(text);
    } catch (_) {}
  }

  String? _countdownAsset(String text) {
    switch (text) {
      case '3':
        return 'audio/count_3.wav';
      case '2':
        return 'audio/count_2.wav';
      case '1':
        return 'audio/count_1.wav';
      case 'GO':
        return 'audio/count_go.wav';
      default:
        return null;
    }
  }

  Future<void> _startRun() async {
    final prepared = _startRunFuture;
    _startRunFuture = null;
    try {
      if (prepared != null) {
        // 倒计时期间已提前请求，正常情况下这里可立即拿到结果
        _currentRun = await prepared;
      } else {
        // 合规（#2）：免测期内或未获得人脸授权/未录入人脸的学生，本次跑步跳过人脸核验
        await _resolveFaceCheckPolicy();
        _currentRun = await ApiService.startRun(_schoolId);
      }
      ApiService.track('run_start', props: {'run_id': _currentRun?.id, 'face_check': _faceCheckEnabled});
      final startPoint = _locationNotifier.value;
      _isRunning = true;
      _isPaused = false;
      _elapsedNotifier.value = 0;
      _distanceNotifier.value = 0;
      _kmSplits.clear();
      _lastSplitKm = 0;
      _lastSplitElapsed = 0;
      _lastAnnouncedKm = 0;
      _lastAnnouncedMin = 0;
      _trackNotifier.value = startPoint != null
          ? [SpeedPoint(point: startPoint, speed: 0, time: DateTime.now())]
          : [];
      _startTimers();
      // 先刷新界面进入跑步状态：定位订阅、通知权限弹窗、前台服务启动都比较耗时，
      // 放在后面异步执行，避免倒计时结束后界面迟迟不切换到跑步状态。
      setState(() {});
      EasyLoading.showSuccess('开始跑步');

      unawaited(_initRunStartup());

      // 持久化会话与恢复信息，用于异常退出后恢复
      await DbService.saveRunSession(
        runId: _currentRun!.id,
        status: 0,
        startTime: _currentRun!.startTime,
      );
      await AppStateService.setLastRoute('/run-page');
      await AppStateService.setLastRunId(_currentRun!.id);
    } catch (e) {
      EasyLoading.dismiss();
      if (!mounted) return;
      final message = e.toString().replaceFirst('Exception: ', '');
      final retry = await showDialog<bool>(
        context: context,
        builder: (ctx) => AppDialog(
          title: '开始跑步失败',
          message: '$message\n\n请检查网络与定位后重试。',
          actions: [
            appDialogButton(
              ctx,
              '重试',
              style: AppDialogActionStyle.primary,
              onTap: () => Navigator.pop(ctx, true),
            ),
            appDialogButton(
              ctx,
              '取消',
              style: AppDialogActionStyle.ghost,
              onTap: () => Navigator.pop(ctx, false),
            ),
          ],
        ),
      );
      if (retry == true && mounted) {
        await _startRun();
      }
    }
  }

  /// 开始跑步后的启动流程：定位采集、通知权限、前台服务。
  /// 全部异步执行，失败只记录日志，不影响跑步本身。
  Future<void> _initRunStartup() async {
    try {
      // 里程段速上限跟随学校配置，保证客户端与服务端算法一致
      LocationService.setSegmentSpeedLimitKmh(_runConfig?.speedMax);
      await LocationService.startTracking(_currentRun!.id);
      // 启动 Android 前台服务，保证锁屏/后台时定位不被回收
      await _requestNotificationPermission();
      await ForegroundService.startRun();
      _updateForegroundNotification();
    } catch (e) {
      developer.log('跑步启动流程异常: $e', name: 'run_page.start');
    }
  }

  /// 跑前自检：定位权限/精度、网络、围栏。返回 false 表示用户取消开始。
  Future<bool> _preRunCheck() async {
    final issues = <String>[];

    final hasPermission = await LocationService.checkPermissions();
    if (!hasPermission) {
      issues.add('未授予定位权限，无法记录跑步轨迹');
    }

    final loc = _locationNotifier.value;
    final acc = _accuracyNotifier.value;
    if (loc == null) {
      issues.add('暂未获取到当前位置，请确认已开启 GPS 并在开阔处等待定位');
    } else if (acc != null && acc > 50) {
      issues.add('当前定位精度较低（约 ${acc.toStringAsFixed(0)} 米），建议移动到开阔处');
    }

    // 直接读取后台心跳的当前状态，避免起跑前再等待一次网络探测超时
    if (ConnectivityService().stateNotifier.value == NetworkState.offline) {
      issues.add('网络不可用，成绩可能延迟上传（仍可离线记录，联网后自动补传）');
    }

    if (_fencePolygon.length >= 3 && loc != null && !_isPointInFence(loc)) {
      issues.add('当前位置不在学校围栏范围内，本次跑步可能被判为无效');
    }

    if (issues.isEmpty) {
      _speak('建议先做三分钟热身，避免拉伤');
      return true;
    }

    if (!mounted) return false;
    final start = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: '跑前自检',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...issues.map((i) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFF59E0B)),
                      const SizedBox(width: 6),
                      Expanded(child: Text(i, style: const TextStyle(fontSize: 13))),
                    ],
                  ),
                )),
            const SizedBox(height: 8),
            const Text('建议先做 3-5 分钟热身（活动踝、膝、髋关节，慢走过渡到慢跑），再开始跑步。',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
        actions: [
          appDialogActionRow([
            appDialogButton(
              ctx,
              '返回准备',
              style: AppDialogActionStyle.ghost,
              onTap: () => Navigator.pop(ctx, false),
            ),
            appDialogButton(
              ctx,
              '仍然开始',
              style: AppDialogActionStyle.primary,
              onTap: () => Navigator.pop(ctx, true),
            ),
          ]),
        ],
      ),
    );
    return start ?? false;
  }

  /// 决定本次跑步是否启用人脸核验。任一查询失败时保守起见仍启用核验。
  Future<void> _resolveFaceCheckPolicy() async {
    try {
      final plan = await ApiService.getStudentRunPlan();
      if (plan['exempted'] == true) {
        _faceCheckEnabled = false;
        return;
      }
    } catch (_) {}
    try {
      final consented = await ApiService.getFaceConsent();
      if (!consented) {
        _faceCheckEnabled = false;
        return;
      }
      final hasFace = await ApiService.getFaceStatus();
      _faceCheckEnabled = hasFace;
    } catch (_) {
      _faceCheckEnabled = true;
    }
  }

  Future<void> _requestNotificationPermission() async {
    if (Platform.isAndroid) {
      final status = await Permission.notification.status;
      if (status.isDenied || status.isRestricted) {
        await Permission.notification.request();
      }
    }
  }

  void _updateForegroundNotification() {
    if (!_isRunning || _currentRun == null) return;
    // 锁屏时通知栏是学生唯一能看到的跑步状态，把异常提示放到副标题
    final String? statusLine;
    if (_gpsWeakNotifier.value) {
      statusLine = 'GPS 信号弱';
    } else if (LocationService.uploadIssueNotifier.value) {
      statusLine = '轨迹同步异常，正在重试';
    } else {
      statusLine = null;
    }
    ForegroundService.updateNotification(
      distanceKm: _distanceNotifier.value,
      durationSeconds: _elapsedNotifier.value,
      statusLine: statusLine,
    );
  }

  Future<void> _pauseRun() async {
    setState(() => _isPaused = true);
    LocationService.pauseTracking();
    _countdownTimer?.cancel();
    _uiTimer?.cancel();
    // 暂停时撤下锁屏横幅，避免系统计时器继续走秒导致时长虚高
    unawaited(LiveActivityService.end());
    if (_currentRun != null) {
      await DbService.saveRunSession(
        runId: _currentRun!.id,
        status: 1,
        startTime: _currentRun!.startTime,
        elapsedSeconds: _elapsedNotifier.value,
        distanceMeters: _distanceNotifier.value * 1000,
      );
    }
  }

  Future<void> _resumeRun() async {
    if (_currentRun == null) return;

    // 若因人脸核验失败暂停，先完成人脸核验，通过后再真正恢复。
    if (_isPausedByFaceCheck) {
      await _triggerFaceCheckForResume();
      return;
    }

    // 恢复前校验当前位置与上次记录位置是否相距过远。
    final session = await DbService.getActiveRunSession();
    if (session != null && session['run_id'] == _currentRun!.id) {
      final check = await _checkResumeDistance(session);
      if (!check.valid) {
        if (check.distance != null) {
          await _showLocationTooFarAndAbandon(check.distance!);
        }
        return;
      }
    }

    setState(() => _isPaused = false);
    LocationService.resumeTracking();
    _startTimers();
    await DbService.saveRunSession(
      runId: _currentRun!.id,
      status: 0,
      startTime: _currentRun!.startTime,
      elapsedSeconds: _elapsedNotifier.value,
      distanceMeters: _distanceNotifier.value * 1000,
    );
  }

  /// 恢复跑步前的人脸核验弹窗。核验通过后自动调用 _resumeRun 真正恢复。
  Future<void> _triggerFaceCheckForResume() async {
    if (_currentRun == null || _isFaceChecking) return;
    // 免测/未授权人脸的学生直接恢复，不再要求核验（#2 合规替代）
    if (!_faceCheckEnabled) {
      _isPausedByFaceCheck = false;
      await _resumeRun();
      return;
    }
    _isFaceChecking = true;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              FaceCameraWidget(
                title: '继续跑步前请先完成人脸核验',
                authenticationTimeout: const Duration(seconds: 20),
                onCaptured: (file) {
                  Navigator.pop(context);
                  _performFaceCheck(file, resumeAfterSuccess: true);
                },
              ),
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.4),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    _isFaceChecking = false;
    _faceCheckCountdown = _nextFaceCheckCountdown();
  }

  /// 跑步中防作弊人脸核验的基础间隔（秒）。
  /// 由学校级配置 faceCheckInterval（分钟）换算；debug 构建固定 30 秒，
  /// 便于模拟器/真机调试时快速触发核验流程，release 正式包严格按学校配置。
  int get _faceCheckBaseSeconds =>
      kDebugMode ? 30 : (_runConfig?.faceCheckInterval ?? 5) * 60;

  /// 生成下一次人脸核验的等待秒数（随机化）。
  ///
  /// 固定间隔会被代跑者预判——在检查点前把手机递给本人即可通过。因此每次
  /// 在基础间隔的 60%~150% 之间随机取值，再叠加 ±20 秒抖动，且不短于 15 秒
  /// （避免频繁弹窗打断跑步）；debug 构建仍保持秒级间隔方便调试。
  int _nextFaceCheckCountdown() {
    final base = _faceCheckBaseSeconds;
    final factor = 0.6 + _random.nextDouble() * 0.9;
    final jitter = _random.nextInt(41) - 20;
    final seconds = (base * factor).round() + jitter;
    return seconds < 15 ? 15 : seconds;
  }

  void _startTimers() {
    _faceCheckCountdown = _nextFaceCheckCountdown();
    // 里程碑计数从当前进度起算，避免恢复/回前台时重复播报
    _lastAnnouncedMin = _elapsedNotifier.value ~/ 600;
    _lastAnnouncedKm = _distanceNotifier.value.floor();

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isRunning || _isPaused) {
        timer.cancel();
        return;
      }
      // 人脸核验弹窗打开期间暂停倒计时，避免弹窗关闭后立即再次触发
      if (_isFaceChecking) return;
      _faceCheckCountdown--;
      if (_faceCheckCountdown <= 0) {
        if (_appInForeground) {
          _faceCheckPending = false;
          _triggerFaceCheck();
          _faceCheckCountdown = _nextFaceCheckCountdown();
        } else {
          // 锁屏/桌面等后台场景：无法弹窗核验，改为语音 + 高优先级通知双重提醒，
          // 应用回到前台后立即弹出核验界面。
          _faceCheckPending = true;
          _faceCheckCountdown = 15;
          // 拉起高优先级提醒：响铃 + 震动 + 锁屏可见，点击可直达核验
          ForegroundService.setFaceCheckAlert(active: true);
          final now = DateTime.now();
          if (_lastFaceRemindAt == null ||
              now.difference(_lastFaceRemindAt!) >= const Duration(seconds: 60)) {
            _lastFaceRemindAt = now;
            _speak('请打开逐光，完成人脸核验');
            _faceCheckRemindCount++;
            // 连续 3 次提醒仍未响应（约 3 分钟）：上报服务端转人工复核，
            // 避免学生锁屏未听到提醒导致成绩直接作废。
            if (_faceCheckRemindCount == 3) {
              _reportFaceCheckMissed();
            }
          }
        }
      }
    });

    _uiTimer?.cancel();
    _elapsedBaseAt = DateTime.now();
    _elapsedBaseValue = _elapsedNotifier.value;
    // 开始或恢复跑步时创建锁屏横幅（iOS 实时活动），已存在则忽略
    unawaited(
      LiveActivityService.start(
        name: '跑步中',
        distanceKm: _distanceNotifier.value,
        elapsedSeconds: _elapsedNotifier.value,
      ),
    );
    _uiTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isRunning || _isPaused) {
        timer.cancel();
        return;
      }
      // 以锚点时间差计算时长，锁屏后回到前台会立即追平，不会少算
      final baseAt = _elapsedBaseAt;
      if (baseAt != null) {
        _elapsedNotifier.value =
            _elapsedBaseValue + DateTime.now().difference(baseAt).inSeconds;
      } else {
        _elapsedNotifier.value = _elapsedNotifier.value + 1;
      }
      // 超过 30 秒没有有效定位时提示信号弱，避免学生误以为跑步卡住
      _gpsWeakNotifier.value = LocationService.secondsSinceLastFix > 30;
      // 每 5 秒刷新一次前台通知
      if (_elapsedNotifier.value % 5 == 0) {
        _updateForegroundNotification();
        // 同步刷新锁屏横幅上的里程
        unawaited(
          LiveActivityService.update(
            distanceKm: _distanceNotifier.value,
            elapsedSeconds: _elapsedNotifier.value,
          ),
        );
      }
      // 里程碑语音播报：每 10 分钟或每 1 公里，以先达到的为准
      final elapsed = _elapsedNotifier.value;
      if (elapsed > 0 && elapsed % 600 == 0 && elapsed ~/ 600 > _lastAnnouncedMin) {
        _lastAnnouncedMin = elapsed ~/ 600;
        _announceProgress();
      } else {
        final km = _distanceNotifier.value.floor();
        if (km > _lastAnnouncedKm) {
          _lastAnnouncedKm = km;
          _announceProgress();
        }
      }
    });
  }

  /// 播报当前跑步进度（时长 + 里程）。
  void _announceProgress() {
    final minutes = _elapsedNotifier.value ~/ 60;
    final km = _distanceNotifier.value;
    _speak('已跑步 $minutes 分钟，当前里程 ${km.toStringAsFixed(2)} 公里');
  }

  /// 用户点击「需要人脸核验」通知回到 App：立即发起核验。
  void _handleNotificationFaceCheck() {
    if (!_isRunning || _isPaused || _currentRun == null) return;
    _faceCheckPending = false;
    _triggerFaceCheck();
  }

  /// 后台多次提醒仍未响应：上报服务端转人工复核，而不是直接作废。
  Future<void> _reportFaceCheckMissed() async {
    final run = _currentRun;
    if (run == null) return;
    try {
      await ApiService.reportFaceCheckMissed(run.id);
      developer.log('人脸核验提醒超时已上报，转人工复核 runId=${run.id}',
          name: 'run_page.face_check');
    } catch (e) {
      developer.log('上报人脸核验超时失败: $e', name: 'run_page.face_check');
    }
  }

  Future<void> _triggerFaceCheck() async {
    if (_currentRun == null || _isFaceChecking) return;
    // 进入核验流程（无论前后台）都先清掉提醒与计数
    ForegroundService.setFaceCheckAlert(active: false);
    _faceCheckRemindCount = 0;
    _lastFaceRemindAt = null;
    // 后台（锁屏/桌面）无法弹出核验界面：标记待处理，由定时器语音提醒，
    // 应用回到前台后立即弹窗核验。
    if (!_appInForeground) {
      _faceCheckPending = true;
      return;
    }
    // 免测/未授权人脸的学生跳过核验（#2 合规替代）
    if (!_faceCheckEnabled) {
      _faceCheckCountdown = _nextFaceCheckCountdown();
      return;
    }
    // 模拟定位模式下跳过活体人脸核验，避免模拟器/自动化测试没有真实人脸导致流程中断。
    // 但 kDebugMode 下 FaceCameraWidget 已有 asset mock，可完整走通链路，故不再跳过。
    if (LocationService.simulationEnabled && !kDebugMode) {
      _faceCheckCountdown = _nextFaceCheckCountdown();
      return;
    }
    _isFaceChecking = true;
    // 核验期间暂停里程累积：防止边跑边等核验、或直接关闭弹窗逃避核验刷里程。
    LocationService.pauseTracking();
    bool captured = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              FaceCameraWidget(
                title: '跑步人脸核验，请将面部置于框内',
                authenticationTimeout: const Duration(seconds: 20),
                onCaptured: (file) {
                  captured = true;
                  Navigator.pop(context);
                  _performFaceCheck(file);
                },
              ),
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.4),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    _isFaceChecking = false;
    // 弹窗关闭后重新给予完整的间隔时间，避免连续弹窗
    _faceCheckCountdown = _nextFaceCheckCountdown();

    if (!captured) {
      // 未拍照直接关闭弹窗：视为放弃核验，计一次失败并暂停跑步，
      // 恢复前必须重新核验，防止用关闭按钮逃避检查。
      _consecutiveFaceFailures++;
      if (_consecutiveFaceFailures >= (_runConfig?.maxFaceFailCount ?? 3)) {
        await _markRunAbnormalByFaceAndExit();
        return;
      }
      await _pauseRunForFaceCheck();
      await _showFaceCheckFailedDialog('未完成核验，跑步已暂停');
    }
    // captured=true 时由 _performFaceCheck 负责恢复计程或暂停。
  }

  /// 人脸核验失败后弹出对话框，提供"重新识别"路径：
  /// 用户可立即重新核验（核验通过后自动恢复跑步），或选择稍后再说（保持暂停）。
  /// 多次识别不通过时还可提交人工核验申请，交由管理员处理。
  Future<void> _showFaceCheckFailedDialog(String message) async {
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AppDialog(
        title: '人脸核验未通过',
        message: '$message。\n\n点击"重新识别"立即再次核验，核验通过后自动恢复跑步；'
            '也可稍后点击"继续"按钮完成核验。\n\n'
            '若多次拍摄均无法通过（如光线、遮挡、容貌变化），可申请人工核验。',
        actions: [
          appDialogButton(
            ctx,
            '申请人工核验',
            style: AppDialogActionStyle.ghost,
            onTap: () => Navigator.pop(ctx, 'manual'),
          ),
          appDialogButton(
            ctx,
            '稍后再说',
            style: AppDialogActionStyle.ghost,
            onTap: () => Navigator.pop(ctx, 'later'),
          ),
          appDialogButton(
            ctx,
            '重新识别',
            style: AppDialogActionStyle.primary,
            onTap: () => Navigator.pop(ctx, 'retry'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'retry') {
      await _triggerFaceCheckForResume();
    } else if (action == 'manual') {
      await _requestManualCheck();
    }
  }

  /// 提交人脸人工核验申请，由管理员在后台核验后处理该次跑步记录。
  Future<void> _requestManualCheck() async {
    if (_currentRun == null) return;
    try {
      EasyLoading.show(status: '提交中...');
      await ApiService.requestFaceManualCheck(
        _currentRun!.id,
        note: '人脸核验多次未通过，申请人工核验',
      );
      EasyLoading.dismiss();
      EasyLoading.showSuccess('已提交，请联系老师等待人工核验结果');
    } catch (e) {
      EasyLoading.dismiss();
      EasyLoading.showError('提交失败: $e');
    }
  }

  Future<void> _performFaceCheck(File imageFile, {bool resumeAfterSuccess = false}) async {
    final startAt = DateTime.now();
    try {
      EasyLoading.show(status: '人脸核验中...', maskType: EasyLoadingMaskType.clear);

      // 端侧已在 FaceCameraWidget 完成活体检测，直接上传由后端完成特征提取与比对
      final response = await FaceService.verifyFace(_currentRun!.id, imageFile);
      final cost = DateTime.now().difference(startAt).inMilliseconds;
      developer.log('人脸核验接口耗时 ${cost}ms', name: 'run_page.face_check');

      if (response.code == 200 && response.data != null && response.data!.checkResult == 1) {
        EasyLoading.dismiss();
        EasyLoading.showSuccess('核验通过');
        _faceCheckCountdown = _nextFaceCheckCountdown();
        _consecutiveFaceFailures = 0;
        if (resumeAfterSuccess) {
          _isPausedByFaceCheck = false;
          await _resumeRun();
        } else {
          // 核验期间被暂停的里程累积在此恢复
          LocationService.resumeTracking();
        }
        return;
      }

      // 核验未通过：按要求改为暂停跑步，用户可点击继续并重新核验后恢复。
      EasyLoading.dismiss();
      final rawMsg = response.msg.isNotEmpty ? response.msg : '核验失败，跑步已暂停';
      if (rawMsg.contains('不存在') || rawMsg.contains('已结束')) {
        // 后端已提前结束该记录，清理本地状态并退出，避免用户反复暂停/恢复死循环
        EasyLoading.showInfo('该跑步记录已被后端结束，本地状态已清理');
        await _clearRunAndExit();
        return;
      }
      final String displayMsg;
      if (response.code != 200) {
        displayMsg = rawMsg;
      } else if (response.data?.checkResult == 2) {
        displayMsg = '核验未通过，跑步已暂停';
      } else {
        displayMsg = rawMsg;
      }
      _consecutiveFaceFailures++;
      if (_consecutiveFaceFailures >= (_runConfig?.maxFaceFailCount ?? 3)) {
        await _markRunAbnormalByFaceAndExit();
        return;
      }
      await _pauseRunForFaceCheck();
      // 提供"重新识别"路径：用户可立即再次核验，通过后自动恢复跑步
      await _showFaceCheckFailedDialog(displayMsg);
    } catch (e) {
      EasyLoading.dismiss();
      EasyLoading.showError('核验失败: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('异常: $e'), duration: const Duration(seconds: 4)),
        );
      }
      // 网络/服务异常时不直接作废跑步，而是回到跑步页，让用户手动结束或重试
      if (!resumeAfterSuccess) {
        // 跑步中核验异常：恢复里程累积，避免用户被无故"卡停"
        LocationService.resumeTracking();
      }
    }
  }

  /// 因人脸核验失败暂停跑步，保存状态为 2，恢复前必须先重新核验。
  Future<void> _pauseRunForFaceCheck() async {
    if (_currentRun == null) return;
    setState(() {
      _isPaused = true;
      _isPausedByFaceCheck = true;
    });
    LocationService.pauseTracking();
    _countdownTimer?.cancel();
    _uiTimer?.cancel();
    if (_currentRun != null) {
      await DbService.saveRunSession(
        runId: _currentRun!.id,
        status: 2,
        startTime: _currentRun!.startTime,
        elapsedSeconds: _elapsedNotifier.value,
        distanceMeters: _distanceNotifier.value * 1000,
      );
    }
  }

  /// 后端已结束跑步时，清理本地恢复状态并退出跑步页。
  Future<void> _clearRunAndExit() async {
    if (_currentRun == null) return;
    _isRunning = false;
    _isPaused = false;
    _countdownTimer?.cancel();
    _uiTimer?.cancel();
    _holdTimer?.cancel();
    unawaited(LiveActivityService.end());
    try {
      await DbService.clearRunSession(_currentRun!.id);
      await AppStateService.clearLastRoute();
      await AppStateService.clearLastRunId();
    } catch (_) {
      // 清理失败不影响退出
    } finally {
      await ForegroundService.stopRun();
    }
    if (mounted) _exitRunPage();
  }

  /// 服务端已作废/结束本次跑步：停止计时与上传，清理本地会话并说明原因，
  /// 避免继续“空跑”（用户走了几公里却不知道记录早已被作废）。
  Future<void> _handleRunInvalidated(String reason) async {
    if (!mounted) return;
    final runId = _currentRun?.id;
    _countdownTimer?.cancel();
    _uiTimer?.cancel();
    _holdTimer?.cancel();
    _isRunning = false;
    _isPaused = false;
    try {
      if (runId != null) {
        await DbService.clearRunSession(runId);
      }
      await AppStateService.clearLastRoute();
      await AppStateService.clearLastRunId();
    } catch (_) {
      // 清理失败不影响提示与退出
    }
    await ForegroundService.stopRun();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AppDialog(
        title: '本次跑步已被中止',
        message: reason,
        actions: [
          appDialogButton(
            ctx,
            '知道了',
            style: AppDialogActionStyle.primary,
            onTap: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
    if (mounted) _exitRunPage();
  }

  /// 连续人脸核验失败达到阈值：先调用后端作废记录（服务端会落盘轨迹并置为异常），
  /// 成功后再清理本地状态；作废失败（多为断网）时保留本地会话与轨迹，
  /// 避免记录变成既不在正常/异常列表、也无法申诉的孤儿数据。
  Future<void> _markRunAbnormalByFaceAndExit() async {
    if (_currentRun == null) return;
    final runId = _currentRun!.id;
    EasyLoading.show(status: '正在处理...', maskType: EasyLoadingMaskType.black);
    _countdownTimer?.cancel();
    _uiTimer?.cancel();
    _holdTimer?.cancel();

    try {
      await ApiService.abortRun(runId, '人脸核验失败');
      ApiService.track('run_abort', props: {'run_id': runId, 'type': '人脸核验失败'});
      EasyLoading.dismiss();
      EasyLoading.showError('连续人脸核验失败达到上限，本次跑步已标记为异常');
      _isRunning = false;
      _isPaused = false;
      await _clearRunAndExit();
    } catch (e) {
      EasyLoading.dismiss();
      final err = e.toString();
      if (err.contains('不存在') || err.contains('已结束') || err.contains('已作废')) {
        // 后端已结束该记录，本地状态可直接清理
        EasyLoading.showInfo('该跑步记录已被后端结束，本地状态已清理');
        _isRunning = false;
        _isPaused = false;
        await _clearRunAndExit();
        return;
      }
      // 作废失败：保持"核验未通过暂停"状态并保留本地记录，联网后重试
      EasyLoading.showError('作废失败：$e\n本次记录已保留，联网后可继续核验或手动结束');
      if (!mounted) return;
      setState(() {
        _isPaused = true;
        _isPausedByFaceCheck = true;
      });
      LocationService.pauseTracking();
      await DbService.saveRunSession(
        runId: runId,
        status: 2,
        startTime: _currentRun!.startTime,
        elapsedSeconds: _elapsedNotifier.value,
        distanceMeters: _distanceNotifier.value * 1000,
      );
    }
  }

  void _onEndHoldStart() {
    _holdProgressNotifier.value = 0;
    _holdTimer?.cancel();
    // 缩短长按触发时间，避免用户误以为“按钮没反应”。
    const holdDurationMs = 1000.0;
    _holdTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _holdProgressNotifier.value = (_holdProgressNotifier.value + 50 / holdDurationMs).clamp(0, 1);
      if (_holdProgressNotifier.value >= 1.0) {
        timer.cancel();
        HapticFeedback.heavyImpact();
        _tryEndRun();
      }
    });
  }

  void _onEndHoldEnd() {
    _holdTimer?.cancel();
    _holdProgressNotifier.value = 0;
  }

  void _tryEndRun() {
    final minDistance = _runConfig?.minDistance ?? 1.0;
    if (_distanceNotifier.value < minDistance) {
      _showShortDistanceDialog(minDistance);
      return;
    }
    _stopRun();
  }

  void _showShortDistanceDialog(double minDistance) {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AppDialog(
        title: '里程未达标',
        message: '当前里程 ${_distanceNotifier.value.toStringAsFixed(2)} km，未达到最低合格标准 ${minDistance.toStringAsFixed(2)} km。'
            '若现在结束，本次跑步将被记为“记录异常”，可在跑步记录中查看并申诉。',
        actions: [
          appDialogButton(
            context,
            '继续跑步',
            style: AppDialogActionStyle.ghost,
            onTap: () => Navigator.pop(context),
          ),
          appDialogButton(
            context,
            '放弃本次',
            style: AppDialogActionStyle.danger,
            onTap: () async {
              Navigator.pop(context);
              await _abandonRun('未达标');
            },
          ),
          appDialogButton(
            context,
            '结束并记录',
            style: AppDialogActionStyle.primary,
            onTap: () {
              Navigator.pop(context);
              _stopRun();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _abandonRun(String abnormalType) async {
    if (_currentRun == null) return;
    EasyLoading.show(status: '正在放弃跑步...', maskType: EasyLoadingMaskType.black);
    _isRunning = false;
    _isPaused = false;
    _holdProgressNotifier.value = 0;
    _countdownTimer?.cancel();
    _uiTimer?.cancel();
    _holdTimer?.cancel();
    unawaited(LiveActivityService.end());

    try {
      await ApiService.abortRun(_currentRun!.id, abnormalType);
      ApiService.track('run_abort', props: {'run_id': _currentRun!.id, 'type': abnormalType});
      await DbService.clearRunSession(_currentRun!.id);
      await AppStateService.clearLastRoute();
      await AppStateService.clearLastRunId();
      EasyLoading.dismiss();
      EasyLoading.showToast('本次跑步已放弃');
    } catch (e) {
      EasyLoading.dismiss();
      EasyLoading.showError('放弃跑步失败: $e');
    } finally {
      await ForegroundService.stopRun();
    }

    if (mounted) _exitRunPage();
  }

  Future<void> _stopRun() async {
    if (!_isRunning || _currentRun == null) return;

    // 防止用户因网络/服务端处理耗时误以为“按钮点不动”，立即给出 loading 反馈。
    EasyLoading.show(status: '正在结束跑步...', maskType: EasyLoadingMaskType.black);

    _isRunning = false;
    _isPaused = false;
    _holdProgressNotifier.value = 0;
    _countdownTimer?.cancel();
    _uiTimer?.cancel();
    _holdTimer?.cancel();
    unawaited(LiveActivityService.end());

    final runId = _currentRun!.id;

    // 结束定位并 flush 内存中最后一批点位到 Redis；不再读取 SQLite 全量点重复上传，
    // 避免点位过多时请求体过大、结束耗时变长。SQLite 中的本地缓存用于异常恢复/离线重试。
    try {
      await LocationService.stopTracking();
    } catch (_) {
      // 停止定位失败不影响后续结束逻辑
    }

    while (true) {
      try {
        final record = await ApiService.endRun(runId, elapsedSeconds: _elapsedNotifier.value);
        ApiService.track('run_end', props: {
          'run_id': runId,
          'status': record.runStatus,
          'distance': record.totalDistance,
          'duration': _elapsedNotifier.value,
        });

        // 清理本地恢复状态
        await DbService.clearRunSession(runId);
        await AppStateService.clearLastRoute();
        await AppStateService.clearLastRunId();

        EasyLoading.dismiss();
        await ForegroundService.stopRun();
        if (!mounted) return;
        // 用整页成绩详情替换跑步页：轨迹 + 里程/时长/配速等完整数据，
        // 用户点「完成」返回首页后会重新拉取记录列表。
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => RunResultPage(
              record: record,
              track: _trackNotifier.value
                  .map((e) => CoordinateUtils.gcj02ToLatLng(
                        e.point.latitude,
                        e.point.longitude,
                      ))
                  .toList(),
            ),
          ),
        );
        return;
      } on SocketException catch (_) {
        await _savePendingEndRunAndExit(runId, '当前网络不可用，已本地保存跑步记录，联网后自动同步结束');
        return;
      } on TimeoutException catch (_) {
        await _savePendingEndRunAndExit(runId, '结束请求超时，已本地保存跑步记录，联网后自动同步结束');
        return;
      } on HandshakeException catch (_) {
        await _savePendingEndRunAndExit(runId, '网络异常，已本地保存跑步记录，联网后自动同步结束');
        return;
      } catch (e) {
        EasyLoading.dismiss();
        final err = e.toString();
        if (err.contains('不存在') || err.contains('已结束')) {
          // 后端已提前结束该记录（如人脸核验失败后台已作废），清理本地状态即可
          EasyLoading.showInfo('该跑步记录已被后端结束，本地状态已清理');
          await DbService.clearRunSession(runId);
          await AppStateService.clearLastRoute();
          await AppStateService.clearLastRunId();
          break;
        }
        if (!mounted) return;
        // 业务错误不能直接丢弃本次跑步：给一次立即重试，或转入待同步队列
        final message = err.replaceFirst('Exception: ', '');
        final choice = await showDialog<String>(
          context: context,
          builder: (ctx) => AppDialog(
            title: '结束跑步未完成',
            message: '$message\n\n可以立即重试；选择「稍后自动同步」会在联网后自动完成结束，记录不会丢失。',
            actions: [
              appDialogButton(
                ctx,
                '重试结束',
                style: AppDialogActionStyle.primary,
                onTap: () => Navigator.pop(ctx, 'retry'),
              ),
              appDialogButton(
                ctx,
                '稍后自动同步',
                style: AppDialogActionStyle.ghost,
                onTap: () => Navigator.pop(ctx, 'later'),
              ),
            ],
          ),
        );
        if (choice == 'retry') {
          EasyLoading.show(status: '正在结束跑步...', maskType: EasyLoadingMaskType.black);
          continue;
        }
        await _savePendingEndRunAndExit(runId, '结束请求未成功，已本地保存跑步记录，联网后自动同步结束');
        return;
      }
    }

    await ForegroundService.stopRun();
    if (mounted) _exitRunPage();
  }

  Future<void> _savePendingEndRunAndExit(int runId, String message) async {
    await DbService.savePendingEndRun(
      runId: runId,
      status: 0,
      startTime: _currentRun!.startTime,
      elapsedSeconds: _elapsedNotifier.value,
      distanceMeters: _distanceNotifier.value * 1000,
    );
    // 只清会话状态：待结束记录与本地轨迹必须保留，联网后由 retryPendingEndRuns 补传
    await DbService.deleteRunSession(runId);
    await AppStateService.clearLastRoute();
    await AppStateService.clearLastRunId();
    await ForegroundService.stopRun();
    EasyLoading.dismiss();
    if (mounted) {
      EasyLoading.showInfo(message);
      Navigator.pop(context);
    }
  }

  String _formatTime(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  /// 将速度 km/h 转为公里配速：x'xx"/km
  String _formatPace(double speedKmh) {
    if (speedKmh <= 0.1) return "--";
    final totalSeconds = (3600 / speedKmh).round();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return "$minutes'${seconds.toString().padLeft(2, '0')}\"/km";
  }

  /// 根据已用时间和累计里程计算平均配速：x'xx"/km
  String _formatAvgPace() {
    final distanceKm = _distanceNotifier.value;
    final elapsedSeconds = _elapsedNotifier.value;
    if (distanceKm < 0.01 || elapsedSeconds <= 0) return "--";
    final secondsPerKm = elapsedSeconds / distanceKm;
    final minutes = secondsPerKm ~/ 60;
    final seconds = (secondsPerKm % 60).round();
    return "$minutes'${seconds.toString().padLeft(2, '0')}\"/km";
  }

  /// 退出跑步页。若当前是应用恢复后的根路由（无法 pop），则回到首页，避免空白屏。
  void _exitRunPage() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacement(
        MaterialPageRoute(builder: (_) => const StudentMainPage()),
      );
    }
  }

  void _onBackPressed() {
    // 返回主页不暂停跑步，由前台服务保持后台定位与计时。
    // 用户可通过首页“正在跑步”信息栏重新进入跑步页。
    if (_isRunning && _currentRun != null && !_isPaused) {
      _saveRunSessionAsync();
      EasyLoading.showToast('跑步将在后台继续，可从首页返回');
    }
    _exitRunPage();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _uiTimer?.cancel();
    _holdTimer?.cancel();
    LocationService.removeLocationListener(_onLocation);
    LocationService.onRunInvalidated = null;
    LocationService.distanceMetersNotifier.removeListener(_onDistanceChanged);
    _mapController.dispose();
    _flutterTts.stop();
    _audioPlayer.dispose();
    _locationNotifier.dispose();
    _trackNotifier.dispose();
    _distanceNotifier.dispose();
    _speedNotifier.dispose();
    _elapsedNotifier.dispose();
    _holdProgressNotifier.dispose();
    _accuracyNotifier.dispose();
    _locatingNotifier.dispose();
    _gpsWeakNotifier.dispose();
    _userInteractionNotifier.dispose();

    // 页面销毁时不再暂停跑步，也不再停止定位服务。
    // 只要 App 进程还在（前台服务保活），跑步将在后台继续采集轨迹并上传点位。
    // 真正的结束/作废流程会自行调用 LocationService.stopTracking()。
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    _appInForeground = state == AppLifecycleState.resumed;
    // 人脸核验弹窗打开期间，生命周期变化不应暂停或恢复跑步，
    // 避免摄像头唤起/关闭时误触发暂停。
    if (_isFaceChecking) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // 锁屏、切换 App、回到主页等场景只保存当前状态，不暂停跑步。
      // 前台服务会保持定位采集与点位上传。
      if (_isRunning && _currentRun != null && !_isPaused) {
        _saveRunSessionAsync();
      }
    } else if (state == AppLifecycleState.resumed) {
      // 回到前台后清除高优先级提醒，避免核验完成仍留在通知栏
      ForegroundService.setFaceCheckAlert(active: false);
      // 应用回到前台时，若跑步仍在进行中，则校正已用时间并恢复 UI 刷新。
      if (_isRunning && _currentRun != null && !_isPaused) {
        _syncElapsedFromSession();
        _startTimers();
        _saveRunSessionAsync();
        // 后台期间到点的人脸核验：回到前台立即补弹核验界面
        if (_faceCheckPending) {
          _faceCheckPending = false;
          _triggerFaceCheck();
        }
      }
    }
  }

  /// 根据本地持久化的会话校正已用时间，避免后台期间 UI 计时器停止导致时间偏少。
  Future<void> _syncElapsedFromSession() async {
    if (_currentRun == null) return;
    final session = await DbService.getActiveRunSession();
    if (session == null || session['run_id'] != _currentRun!.id) return;
    final savedElapsed = session['elapsed_seconds'] as int? ?? 0;
    final updatedAt = session['updated_at'] as int?;
    int elapsed = savedElapsed;
    if (updatedAt != null) {
      final drift = (DateTime.now().millisecondsSinceEpoch - updatedAt) ~/ 1000;
      if (drift > 0) elapsed += drift;
    }
    _elapsedNotifier.value = elapsed;
  }

  /// 恢复 paused 状态时校验当前位置与上次位置是否相距过远。
  static const double _maxResumeDistanceMeters = 100.0;

  /// 校验当前位置与 [session] 中记录的上次位置差距。
  /// 返回 {valid: 是否允许恢复, distance: 两点间距离（米），无法获取位置时为 null}。
  Future<({bool valid, double? distance})> _checkResumeDistance(Map<String, dynamic> session) async {
    final lastLat = session['last_latitude'] as double?;
    final lastLng = session['last_longitude'] as double?;
    if (lastLat == null || lastLng == null) {
      return (valid: true, distance: null);
    }

    final current = await LocationService.getCurrentLocation();
    if (current == null) {
      // 无法获取当前位置，保持暂停状态，让用户手动点击继续
      return (valid: false, distance: null);
    }

    final distance = _distanceCalc.as(
      LengthUnit.Meter,
      LatLng(lastLat, lastLng),
      LatLng(current.lat, current.lng),
    );

    if (distance > _maxResumeDistanceMeters) {
      return (valid: false, distance: distance);
    }
    return (valid: true, distance: distance);
  }

  /// 显示位置差距过大提示，并放弃本次跑步。
  Future<void> _showLocationTooFarAndAbandon(double distance) async {
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AppDialog(
        title: '位置差距过大',
        message: '当前位置与上次跑步位置相距约 ${distance.toStringAsFixed(0)} 米，'
            '超过允许恢复范围（$_maxResumeDistanceMeters 米），无法继续本次跑步。',
        actions: [
          appDialogButton(
            context,
            '放弃本次',
            style: AppDialogActionStyle.danger,
            onTap: () {
              Navigator.of(context).pop();
              _abandonRun('位置异常');
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          _MapView(
            key: _mapKey,
            mapController: _mapController,
            locationNotifier: _locationNotifier,
            trackNotifier: _trackNotifier,
            userInteractionNotifier: _userInteractionNotifier,
            initialCenter: _initialMapCenter,
            fencePolygon: _fencePolygon,
          ),
          const MapAttribution(),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 8,
            child: Container(
              decoration: BoxDecoration(
                color: _cardColor,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 6)],
              ),
              child: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _onBackPressed,
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            right: 12,
            child: _buildTopStatusBar(),
          ),
          if (_isRunning)
            Positioned(
              top: MediaQuery.of(context).padding.top + 56,
              left: 16,
              right: 16,
              child: _buildSyncBanner(),
            ),
          ValueListenableBuilder<bool>(
            valueListenable: _locatingNotifier,
            builder: (context, locating, _) {
              final hasLocation = _locationNotifier.value != null;
              if (!locating && hasLocation) return const SizedBox.shrink();
              return _buildLocatingOverlay();
            },
          ),
          if (_isRunning) _buildRunningOverlayWrapper(),
          if (!_isRunning) _buildStartOverlayWrapper(),
          if (_isStarting) _buildStartingOverlay(),
        ],
      ),
    );
  }

  /// 顶部状态条：GPS、网络、模拟定位与回到定位合并为一条紧凑胶囊。
  /// 顶部同步/信号提示条：上传连续失败或 GPS 长时间无有效定位时出现
  Widget _buildSyncBanner() {
    return AnimatedBuilder(
      animation: Listenable.merge([
        LocationService.uploadIssueNotifier,
        _gpsWeakNotifier,
      ]),
      builder: (context, _) {
        final uploadIssue = LocationService.uploadIssueNotifier.value;
        final gpsWeak = _gpsWeakNotifier.value;
        if (!uploadIssue && !gpsWeak) return const SizedBox.shrink();
        final text = uploadIssue ? '轨迹同步异常，正在自动重试' : 'GPS 信号较弱，正在搜索定位';
        final color = uploadIssue
            ? (_isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706))
            : (_isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB));
        final icon = uploadIssue ? Icons.sync_problem_rounded : Icons.gps_not_fixed_rounded;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: _cardColor,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(_isDark ? 0.24 : 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopStatusBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(_isDark ? 0.24 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildGpsStrengthContent(),
          _buildNetworkContent(),
          // 模拟定位仅限 debug 构建，防止 release 中被用于作弊
          if (kDebugMode) _buildSimContent(),
          Container(
            width: 1,
            height: 12,
            color: _dividerColor,
            margin: const EdgeInsets.symmetric(horizontal: 8),
          ),
          GestureDetector(
            onTap: _recenter,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.my_location_rounded, size: 15, color: _primaryTextColor),
                const SizedBox(width: 3),
                Text(
                  '定位',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _primaryTextColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGpsStrengthContent() {
    return ValueListenableBuilder<double?>(
      valueListenable: _accuracyNotifier,
      builder: (context, accuracy, _) {
        final (level, color, icon) = _resolveGpsStrength(accuracy);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 3),
            Text(
              'GPS $level',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        );
      },
    );
  }

  (String level, Color color, IconData icon) _resolveGpsStrength(double? accuracy) {
    if (accuracy == null || accuracy <= 0) {
      return ('搜索中', const Color(0xFFDC2626), Icons.signal_cellular_alt_1_bar);
    }
    // 结合实际定位源的阈值：
    //   <=15m  GPS 卫星定位 → 强；<=100m 基站/WiFi 混合 → 中；
    //   <=200m 纯基站 → 弱；>200m 飘定位 → 差。
    if (accuracy <= 15) {
      return ('强', const Color(0xFF16A34A), Icons.signal_cellular_alt);
    }
    if (accuracy <= 100) {
      return ('中', const Color(0xFFD97706), Icons.signal_cellular_alt_2_bar);
    }
    if (accuracy <= 200) {
      return ('弱', const Color(0xFFEA580C), Icons.signal_cellular_alt_1_bar);
    }
    return ('差', const Color(0xFFDC2626), Icons.signal_cellular_alt_1_bar);
  }

  Widget _buildNetworkContent() {
    return ValueListenableBuilder<NetworkState>(
      valueListenable: LocationService.networkStateNotifier,
      builder: (context, state, _) {
        if (state == NetworkState.online) return const SizedBox.shrink();
        final bool checking = state == NetworkState.checking;
        final color = checking ? const Color(0xFFD97706) : const Color(0xFFDC2626);
        final icon = checking ? Icons.cloud_sync : Icons.cloud_off;
        final text = checking ? '同步中' : '已离线';
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 1,
              height: 12,
              color: _dividerColor,
              margin: const EdgeInsets.symmetric(horizontal: 8),
            ),
            SizedBox(
              width: 13,
              height: 13,
              child: checking
                  ? CircularProgressIndicator(strokeWidth: 2, color: color)
                  : Icon(icon, size: 13, color: color),
            ),
            const SizedBox(width: 3),
            Text(
              text,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        );
      },
    );
  }

  /// 调试模式开关：启用后使用模拟路线代替真实 GPS，方便在模拟器上测试。
  Widget _buildSimContent() {
    return StatefulBuilder(
      builder: (context, setLocalState) {
        final enabled = LocationService.simulationEnabled;
        final color = enabled ? const Color(0xFFEA580C) : const Color(0xFFD97706);
        return GestureDetector(
          onTap: () {
            if (enabled) {
              LocationService.disableSimulation();
            } else {
              LocationService.enableSimulation();
            }
            setLocalState(() {});
            EasyLoading.showToast(enabled ? '已关闭模拟定位' : '已启用模拟定位');
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 1,
                height: 12,
                color: _dividerColor,
                margin: const EdgeInsets.symmetric(horizontal: 8),
              ),
              Icon(Icons.route_rounded, size: 13, color: color),
              const SizedBox(width: 3),
              Text(
                enabled ? '模拟中' : '模拟',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLocatingOverlay() {
    return Container(
      color: Colors.black.withOpacity(0.55),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 64,
            height: 64,
            child: CircularProgressIndicator(
              color: Color(0xFFFFD700),
              strokeWidth: 4,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '正在定位...',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<double?>(
            valueListenable: _accuracyNotifier,
            builder: (context, accuracy, _) {
              if (accuracy == null) return const SizedBox.shrink();
              return Text(
                '当前精度: ${accuracy.toStringAsFixed(1)} m',
                style: const TextStyle(fontSize: 14, color: Colors.white70),
              );
            },
          ),
          const SizedBox(height: 24),
          TextButton.icon(
            onPressed: () {
              _locatingNotifier.value = false;
            },
            icon: const Icon(Icons.map, color: Colors.white70),
            label: const Text('先查看地图', style: TextStyle(color: Colors.white70)),
          ),
        ],
      ),
    );
  }

  Widget _buildStartOverlayWrapper() {
    return AnimatedBuilder(
      animation: Listenable.merge([_locatingNotifier, _accuracyNotifier, _locationNotifier]),
      builder: (context, _) {
        if (_locatingNotifier.value) return const SizedBox.shrink();
        return _buildStartOverlay();
      },
    );
  }

  Widget _buildStartOverlay() {
    final accuracy = _accuracyNotifier.value;
    final bool poorAccuracy = accuracy != null && accuracy > 80;
    final bool noLocation = _locationNotifier.value == null;

    return Positioned(
      bottom: 40,
      left: 0,
      right: 0,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (accuracy != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: (poorAccuracy ? const Color(0xFFD97706) : const Color(0xFF16A34A))
                      .withOpacity(_isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '定位精度 ${accuracy.toStringAsFixed(1)}m',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: poorAccuracy
                        ? (_isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309))
                        : (_isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D)),
                  ),
                ),
              ),
            ElevatedButton(
              onPressed: noLocation ? null : _onStartPressed,
              style: ElevatedButton.styleFrom(
                shape: const CircleBorder(),
                fixedSize: const Size(106, 106),
                backgroundColor: const Color(0xFFFFD700),
                foregroundColor: const Color(0xFF111827),
                elevation: 0,
                padding: EdgeInsets.zero,
                disabledBackgroundColor: _isDark ? Colors.white24 : const Color(0xFFD1D5DB),
              ),
              child: const Icon(Icons.play_arrow_rounded, size: 60),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: _cardColor,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(_isDark ? 0.24 : 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                noLocation ? '等待定位中' : '开始跑步',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
              ),
            ),
            if (poorAccuracy)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '定位精度较差，建议到开阔地带',
                  style: TextStyle(
                    fontSize: 12,
                    color: _isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStartingOverlay() {
    return Container(
      color: Colors.black.withOpacity(0.55),
      alignment: Alignment.center,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        decoration: BoxDecoration(
          color: _cardColor,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                valueColor: AlwaysStoppedAnimation<Color>(
                  _isDark ? const Color(0xFFFFD700) : const Color(0xFF111827),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '正在准备...',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: _primaryTextColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRunningOverlayWrapper() {
    return AnimatedBuilder(
      animation: Listenable.merge([
        _elapsedNotifier,
        _distanceNotifier,
        _speedNotifier,
        _holdProgressNotifier,
      ]),
      builder: (context, _) => _buildRunningOverlay(),
    );
  }

  Widget _buildRunningOverlay() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        decoration: BoxDecoration(
          color: _cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 16)],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_insideFence)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEA580C).withOpacity(_isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.wrong_location_rounded,
                        size: 16,
                        color: _isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '已离开学校围栏范围，超出部分可能不计入有效成绩',
                          style: TextStyle(
                            fontSize: 12,
                            color: _isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    if (_kmSplits.isNotEmpty)
                      Expanded(
                        child: Text(
                          '分段: ${_kmSplits.map((s) => '${s['km']}km ${_formatPace(1000 / (s['seconds'] as int) * 3.6)}').join('  ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                        ),
                      )
                    else
                      const Spacer(),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: _toggleVoice,
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_voiceEnabled ? Icons.volume_up : Icons.volume_off,
                                size: 16, color: _secondaryTextColor),
                            const SizedBox(width: 4),
                            Text(_voiceEnabled ? '语音开' : '语音关',
                                style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: _fieldColor,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildMetric(
                        '里程',
                        _distanceNotifier.value.toStringAsFixed(2),
                        'km',
                      ),
                    ),
                    _buildMetricDivider(),
                    Expanded(
                      child: _buildMetric('时长', _formatTime(_elapsedNotifier.value), ''),
                    ),
                    _buildMetricDivider(),
                    Expanded(
                      child: _buildMetric('实时配速', _formatPace(_speedNotifier.value), ''),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '平均配速 ${_formatAvgPace()}',
                style: TextStyle(fontSize: 12, color: _secondaryTextColor),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildCircleButton(
                    icon: _isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    label: _isPaused ? '继续' : '暂停',
                    onTap: _isPaused ? _resumeRun : _pauseRun,
                  ),
                  const SizedBox(width: 64),
                  _buildEndButton(),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCircleButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: const Color(0xFFFFD700),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFFD700).withOpacity(0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(icon, color: const Color(0xFF111827), size: 30),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _secondaryTextColor),
        ),
      ],
    );
  }

  Widget _buildEndButton() {
    return ValueListenableBuilder<double>(
      valueListenable: _holdProgressNotifier,
      builder: (context, holdProgress, _) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTapDown: (_) {
                // 模拟定位时点击即结束，方便在模拟器/自动化测试中操作。
                if (LocationService.simulationEnabled) {
                  _tryEndRun();
                } else {
                  _onEndHoldStart();
                }
              },
              onTapUp: (_) => _onEndHoldEnd(),
              onTapCancel: _onEndHoldEnd,
              onTap: () {
                if (LocationService.simulationEnabled) {
                  _tryEndRun();
                } else {
                  EasyLoading.showToast('长按结束跑步');
                }
              },
              child: SizedBox(
                width: 78,
                height: 78,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 78,
                      height: 78,
                      child: CircularProgressIndicator(
                        value: holdProgress.clamp(0, 1),
                        strokeWidth: 4,
                        backgroundColor: const Color(0xFFDC2626).withOpacity(_isDark ? 0.24 : 0.16),
                        valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFDC2626)),
                      ),
                    ),
                    Container(
                      width: 62,
                      height: 62,
                      decoration: const BoxDecoration(
                        color: Color(0xFFDC2626),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.stop_rounded, color: Colors.white, size: 30),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              holdProgress > 0 ? '松开结束' : '结束跑步',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _secondaryTextColor),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMetric(String label, String value, String unit) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _primaryTextColor),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 2),
              Text(unit, style: TextStyle(fontSize: 11, color: _secondaryTextColor)),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
      ],
    );
  }

  Widget _buildMetricDivider() {
    return Container(width: 1, height: 28, color: _dividerColor);
  }
}

/// 独立地图组件：使用 ValueNotifier 仅重建 Marker/Polyline，不重建瓦片层
class _MapView extends StatefulWidget {
  final MapController mapController;
  final ValueNotifier<LatLng?> locationNotifier;
  final ValueNotifier<List<SpeedPoint>> trackNotifier;
  final ValueNotifier<DateTime> userInteractionNotifier;
  final LatLng initialCenter;
  /// 学校围栏多边形，用于地图可视化（为空则不绘制）
  final List<LatLng> fencePolygon;

  const _MapView({
    super.key,
    required this.mapController,
    required this.locationNotifier,
    required this.trackNotifier,
    required this.userInteractionNotifier,
    required this.initialCenter,
    this.fencePolygon = const [],
  });

  @override
  State<_MapView> createState() => _MapViewState();
}

class _MapViewState extends State<_MapView> {
  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: widget.mapController,
      options: MapOptions(
        // 首次定位前使用缓存定位或中国区域默认中心，避免显示海洋造成“定位偏差”错觉
        initialCenter: widget.initialCenter,
        initialZoom: 14,
        onMapEvent: (event) {
          // 用户手动拖动/缩放时更新交互时间，暂停自动跟随
          if (event.source != MapEventSource.mapController) {
            widget.userInteractionNotifier.value = DateTime.now();
          }
        },
      ),
      children: [
        const MapTileLayer(),
        if (widget.fencePolygon.length >= 3)
          PolygonLayer(
            polygons: [
              Polygon(
                points: widget.fencePolygon
                    .map((p) => CoordinateUtils.gcj02ToLatLng(
                          p.latitude,
                          p.longitude,
                        ))
                    .toList(),
                color: const Color(0x334A90E2),
                borderColor: const Color(0xCC4A90E2),
                borderStrokeWidth: 2,
              ),
            ],
          ),
        ValueListenableBuilder<List<SpeedPoint>>(
          valueListenable: widget.trackNotifier,
          builder: (context, track, _) {
            if (track.length < 2) return const SizedBox.shrink();
            return SpeedGradientPolyline(
              points: track
                  .map((e) => SpeedPoint(
                        point: CoordinateUtils.gcj02ToLatLng(
                          e.point.latitude,
                          e.point.longitude,
                        ),
                        speed: e.speed,
                        time: e.time,
                      ))
                  .toList(),
              strokeWidth: 5,
            );
          },
        ),
        ValueListenableBuilder<LatLng?>(
          valueListenable: widget.locationNotifier,
          builder: (context, location, _) {
            if (location == null) return const SizedBox.shrink();
            return MarkerLayer(
              markers: [
                Marker(
                  point: CoordinateUtils.gcj02ToLatLng(
                    location.latitude,
                    location.longitude,
                  ),
                  width: 28,
                  height: 28,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFD700),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 4)],
                    ),
                    child: const Icon(Icons.my_location, color: Colors.white, size: 16),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
