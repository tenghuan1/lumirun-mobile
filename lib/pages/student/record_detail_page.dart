import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:smart_run_mobile/models/student/run.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/services/student/db_service.dart';
import 'package:smart_run_mobile/widgets/map_attribution.dart';
import 'package:smart_run_mobile/widgets/map_tile_layer.dart';
import 'package:smart_run_mobile/widgets/speed_gradient_polyline.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'appeal_page.dart';

class RecordDetailPage extends StatefulWidget {
  final Map<String, dynamic> record;
  const RecordDetailPage({super.key, required this.record});

  @override
  State<RecordDetailPage> createState() => _RecordDetailPageState();
}

class _RecordDetailPageState extends State<RecordDetailPage> {
  bool _loading = true;
  List<SpeedPoint> _points = [];
  List<String> _abnormalReasons = [];
  bool _showAllDetails = false;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    List<LocationPoint> points = [];
    List<String> reasons = [];
    String? errMsg;
    try {
      final detail = await ApiService.getStudentRunRecordDetail(widget.record['id']);
      final rawReasons = detail['systemAbnormalReasons'];
      if (rawReasons is List) {
        reasons = rawReasons.map((e) => e.toString()).toList();
      }
      final rawPoints = detail['points'];
      if (rawPoints is List && rawPoints.isNotEmpty) {
        points = rawPoints.map((p) => LocationPoint(
          longitude: p['longitude'],
          latitude: p['latitude'],
          locTime: p['locTime'],
          speed: p['speed'],
          gpsAccuracy: p['gpsAccuracy'],
        )).toList();
      } else {
        points = await ApiService.getTracePoints(widget.record['id']);
      }
    } catch (e) {
      errMsg = e.toString();
      // 后端不可达时，尝试从本地 SQLite 读取已缓存的轨迹点，
      // 确保离线/弱网场景下也能回放跑步路线。
      try {
        points = await DbService.getLocationPoints(widget.record['id']);
      } catch (_) {
        points = [];
      }
    }

    if (points.isEmpty && errMsg != null) {
      EasyLoading.showError('加载详情失败: $errMsg');
    } else if (errMsg != null && points.isNotEmpty) {
      EasyLoading.showToast('当前离线，已加载本地保存的轨迹');
    }

    if (!mounted) return;
    setState(() {
      _points = _toSpeedPoints(points);
      _abnormalReasons = reasons;
      _loading = false;
    });
  }

  List<SpeedPoint> _toSpeedPoints(List<LocationPoint> points) {
    return points.map((p) {
      DateTime? time;
      try {
        time = DateTime.parse(p.locTime);
      } catch (_) {}
      return SpeedPoint(
        point: LatLng(p.latitude, p.longitude),
        speed: p.speed,
        time: time,
      );
    }).toList();
  }

  List<LatLng> get _latLngPoints => _points.map((p) => p.point).toList();

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);

  int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? 0;
  }

  double _parseDouble(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0;
  }

  String _statusText(int status) {
    switch (status) {
      case 0: return '进行中';
      case 1: return '正常完成';
      case 2: return '人脸失败';
      case 3: return '越界作废';
      case 4: return '异常作废';
      case 5: return '申诉中';
      case 6: return '记录异常';
      default: return '未知';
    }
  }

  Color _statusColor(int status) {
    if (_isDark) {
      switch (status) {
        case 0: return const Color(0xFFFBBF24);
        case 1: return const Color(0xFF4ADE80);
        case 2: return const Color(0xFFF87171);
        case 3: return const Color(0xFFFB923C);
        case 4: return const Color(0xFF9CA3AF);
        case 5: return const Color(0xFF60A5FA);
        case 6: return const Color(0xFFF87171);
        default: return const Color(0xFF9CA3AF);
      }
    }
    switch (status) {
      case 0: return const Color(0xFFD97706);
      case 1: return const Color(0xFF16A34A);
      case 2: return const Color(0xFFDC2626);
      case 3: return const Color(0xFFEA580C);
      case 4: return const Color(0xFF6B7280);
      case 5: return const Color(0xFF2563EB);
      case 6: return const Color(0xFFDC2626);
      default: return const Color(0xFF6B7280);
    }
  }

  IconData _statusIcon(int status) {
    switch (status) {
      case 0: return Icons.timer_outlined;
      case 1: return Icons.check_circle_outline_rounded;
      case 2: return Icons.face_retouching_off_outlined;
      case 3: return Icons.wrong_location_outlined;
      case 5: return Icons.pending_actions_outlined;
      case 6: return Icons.warning_amber_rounded;
      default: return Icons.info_outline_rounded;
    }
  }

  bool get _canAppeal {
    final status = _parseInt(widget.record['runStatus']);
    return status == 2 || status == 3 || status == 4 || status == 6;
  }

  /// 将速度 km/h 转为公里配速：x'xx"（不携带 /km 后缀，避免和「平均配速」标签重复）
  String _formatPace(dynamic speedKmh) {
    final double? s = speedKmh == null ? null : double.tryParse(speedKmh.toString());
    if (s == null || s <= 0.1) return '--';
    final totalSeconds = (3600 / s).round();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return "$minutes'${seconds.toString().padLeft(2, '0')}\"";
  }

  /// 起止时间统一为「yyyy-MM-dd HH:mm」。
  /// 后端可能返回 yyyy-MM-dd HH:mm:ss，也可能是 ISO 的 yyyy-MM-ddTHH:mm:ss，
  /// 这里统一处理后只保留到分钟，避免秒级数字干扰阅读。
  String _formatDateTime(dynamic raw) {
    if (raw == null) return '-';
    final str = raw.toString();
    final parsed = DateTime.tryParse(str);
    if (parsed == null) return str;
    final local = parsed.isUtc ? parsed.toLocal() : parsed;
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  String _formatDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$m:$ss';
  }

  Future<void> _openAppeal() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AppealPage(record: widget.record)),
    );
    if (result == true) {
      _loadDetail();
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    return Scaffold(
      appBar: AppBar(
        title: const Text('记录详情'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildStatusBanner(record),
                  const SizedBox(height: 12),
                  _buildMetricsCard(record),
                  const SizedBox(height: 12),
                  _buildMapCard(),
                  const SizedBox(height: 12),
                  _buildDetailCard(record),
                ],
              ),
            ),
      bottomNavigationBar: _canAppeal && !_loading
          ? SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: ElevatedButton(
                onPressed: _openAppeal,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFFD700),
                  foregroundColor: const Color(0xFF111827),
                  elevation: 0,
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text('发起申诉', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            )
          : null,
    );
  }

  Widget _buildStatusBanner(Map<String, dynamic> record) {
    final status = _parseInt(record['runStatus']);
    final color = _statusColor(status);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(_isDark ? 0.16 : 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: color.withOpacity(0.16), shape: BoxShape.circle),
            child: Icon(_statusIcon(status), color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _statusText(status),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _primaryTextColor),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatDateTime(record['startTime']),
                  style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsCard(Map<String, dynamic> record) {
    final distance = _parseDouble(record['totalDistance']);
    final duration = _formatDuration(_parseInt(record['totalTime']));
    final pace = _formatPace(record['avgSpeed']);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      decoration: BoxDecoration(color: _cardColor, borderRadius: BorderRadius.circular(16)),
      child: IntrinsicHeight(
        child: Row(
          children: [
            _buildMetricItem(distance.toStringAsFixed(2), 'km', '里程'),
            _buildMetricDivider(),
            _buildMetricItem(duration, '', '时长'),
            _buildMetricDivider(),
            _buildMetricItem(pace, '', '平均配速'),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricItem(String value, String unit, String label) {
    return Expanded(
      child: Column(
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _primaryTextColor),
              ),
              if (unit.isNotEmpty)
                Text(' $unit', style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
            ],
          ),
          const SizedBox(height: 6),
          Text(label, style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
        ],
      ),
    );
  }

  Widget _buildMetricDivider() {
    return Container(width: 1, height: 32, color: _dividerColor);
  }

  Widget _buildMapCard() {
    // 地图最大化：高度接近宽度，保证一屏能看清整条路线；
    // 用 CameraFit.bounds 自动缩放到轨迹范围，而不是固定 zoom。
    final hasTrack = _latLngPoints.length >= 2;
    // 起终点几乎重合时不做 CameraFit，否则会放大到只剩纯色瓦片的层级
    final tooShort = hasTrack &&
        (_latLngPoints.first.latitude - _latLngPoints.last.latitude).abs() <
            0.0002 &&
        (_latLngPoints.first.longitude - _latLngPoints.last.longitude).abs() <
            0.0002;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        color: _cardColor,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 宽度由外层决定，这里让高度 ≈ 宽度 × 0.85，形成接近正方形的视图
            final height = constraints.maxWidth * 0.85;
            return SizedBox(
              height: height,
              child: Stack(
                children: [
                  FlutterMap(
                    options: MapOptions(
                      // 卫星影像底图偏深，避免瓦片加载前闪白
                      backgroundColor: const Color(0xFF2B2F33),
                      initialCameraFit: hasTrack && !tooShort
                          ? CameraFit.bounds(
                              bounds: LatLngBounds.fromPoints(_latLngPoints),
                              padding: const EdgeInsets.all(40),
                              // 更高层级在天地图只有建筑轮廓，放大反而看不清
                              maxZoom: 15,
                            )
                          : null,
                      initialCenter: _latLngPoints.isNotEmpty
                          ? _latLngPoints.first
                          : const LatLng(39.9042, 116.4074),
                      initialZoom: tooShort ? 13 : 15,
                    ),
                    children: [
                      // 矢量底图在该区域只有约 10 级灰阶差，接近纯白，
                      // 只有卫星影像能看清建筑与道路
                      const MapTileLayer(
                        fadeIn: false,
                        style: MapTileStyle.satellite,
                      ),
                      if (hasTrack) AnimatedSpeedGradientPolyline(points: _points),
                      if (_latLngPoints.isNotEmpty)
                        MarkerLayer(
                          markers: [
                            Marker(point: _latLngPoints.first, width: 24, height: 24, child: const Icon(Icons.location_on, color: Colors.green)),
                            Marker(point: _latLngPoints.last, width: 24, height: 24, child: const Icon(Icons.location_on, color: Colors.red)),
                          ],
                        ),
                    ],
                  ),
                  const MapAttribution(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildDetailCard(Map<String, dynamic> record) {
    final hasMore = record['abnormalType'] != null || _abnormalReasons.isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(color: _cardColor, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildDetailRow('开始时间', _formatDateTime(record['startTime'])),
          _buildDetailRow('结束时间', _formatDateTime(record['endTime'])),
          if (hasMore) ...[
            if (_showAllDetails) ...[
              if (record['abnormalType'] != null)
                _buildDetailRow('异常类型', record['abnormalType'].toString()),
              if (_abnormalReasons.isNotEmpty) _buildAbnormalReasons(),
            ],
            Center(
              child: TextButton(
                onPressed: () => setState(() => _showAllDetails = !_showAllDetails),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_showAllDetails ? '收起' : '查看全部数据', style: const TextStyle(fontSize: 13)),
                    Icon(
                      _showAllDetails ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(label, style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: _primaryTextColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAbnormalReasons() {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFEF4444).withOpacity(_isDark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '系统判定原因',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFDC2626)),
            ),
            const SizedBox(height: 6),
            ..._abnormalReasons.map((reason) => Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 14),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      reason,
                      style: TextStyle(fontSize: 13, color: _isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C)),
                    ),
                  ),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }
}
