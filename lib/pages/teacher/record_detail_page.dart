import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:smart_run_mobile/models/student/run.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/widgets/app_dialog.dart';
import 'package:smart_run_mobile/widgets/map_attribution.dart';
import 'package:smart_run_mobile/widgets/map_tile_layer.dart';
import 'package:smart_run_mobile/widgets/speed_gradient_polyline.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

class TeacherRecordDetailPage extends StatefulWidget {
  final Map<String, dynamic> record;
  const TeacherRecordDetailPage({super.key, required this.record});

  @override
  State<TeacherRecordDetailPage> createState() => _TeacherRecordDetailPageState();
}

class _TeacherRecordDetailPageState extends State<TeacherRecordDetailPage> {
  bool _loading = true;
  List<SpeedPoint> _points = [];
  List<String> _abnormalReasons = [];
  List<Map<String, dynamic>> _faceChecks = [];
  List<Map<String, dynamic>> _appeals = [];

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    final runId = _toInt(widget.record['id']);
    if (runId == null) {
      EasyLoading.showError('记录 ID 无效');
      setState(() => _loading = false);
      return;
    }
    try {
      final detail = await ApiService.getRunRecordDetail(runId);
      final rawPoints = detail['points'];
      List<LocationPoint> points = [];
      if (rawPoints is List && rawPoints.isNotEmpty) {
        points = rawPoints.map((p) => LocationPoint(
          longitude: p['longitude'],
          latitude: p['latitude'],
          locTime: p['locTime'],
          speed: p['speed'],
          gpsAccuracy: p['gpsAccuracy'],
        )).toList();
      } else {
        points = await ApiService.getTracePoints(runId);
      }

      final rawReasons = detail['systemAbnormalReasons'];
      final reasons = rawReasons is List ? rawReasons.map((e) => e.toString()).toList() : <String>[];

      final rawFaceChecks = detail['faceChecks'];
      final faceChecks = rawFaceChecks is List
          ? rawFaceChecks.map((e) => e is Map<String, dynamic> ? e : <String, dynamic>{}).toList()
          : <Map<String, dynamic>>[];

      final rawAppeals = detail['appeals'];
      final appeals = rawAppeals is List
          ? rawAppeals.map((e) => e is Map<String, dynamic> ? e : <String, dynamic>{}).toList()
          : <Map<String, dynamic>>[];

      setState(() {
        _points = _toSpeedPoints(points);
        _abnormalReasons = reasons;
        _faceChecks = faceChecks;
        _appeals = appeals;
        _loading = false;
      });
    } catch (e) {
      EasyLoading.showError('加载详情失败: $e');
      setState(() => _loading = false);
    }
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

  String _formatPace(dynamic speedKmh) {
    final double? s = speedKmh == null ? null : double.tryParse(speedKmh.toString());
    if (s == null || s <= 0.1) return '--';
    final totalSeconds = (3600 / s).round();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return "$minutes'${seconds.toString().padLeft(2, '0')}\"/km";
  }

  Future<void> _audit(int action) async {
    final runId = _toInt(widget.record['id']);
    if (runId == null) {
      EasyLoading.showError('记录 ID 无效，无法审核');
      return;
    }

    final remarkController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: action == 1 ? '通过记录' : '作废记录',
        message: action == 1 ? '确认将该记录标记为有效？' : '确认将该记录作废？',
        content: TextField(
          controller: remarkController,
          decoration: const InputDecoration(hintText: '备注（可选）', border: OutlineInputBorder()),
        ),
        actions: [
          appDialogActionRow([
            appDialogButton(ctx, '取消', onTap: () => Navigator.pop(ctx, false)),
            appDialogButton(
              ctx,
              action == 1 ? '通过' : '作废',
              style: action == 1 ? AppDialogActionStyle.primary : AppDialogActionStyle.danger,
              onTap: () => Navigator.pop(ctx, true),
            ),
          ]),
        ],
      ),
    );
    if (confirmed != true) return;

    EasyLoading.show(status: '处理中...');
    try {
      await ApiService.auditRunRecord(runId, action, remarkController.text.trim());
      EasyLoading.showSuccess('操作成功');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      EasyLoading.showError('操作失败: $e');
    } finally {
      EasyLoading.dismiss();
    }
  }

  int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is double) return value.toInt();
    return int.tryParse(value.toString());
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);
  Color get _fieldColor => _isDark ? Colors.white10 : const Color(0xFFF5F6FA);
  Color get _goldFill => const Color(0xFFFFD700);
  Color get _dangerColor => _isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
  Color get _warnColor => _isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);

  BoxDecoration get _cardDecoration => BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(_isDark ? 0.24 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final status = _toInt(record['runStatus']) ?? 0;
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
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildInfoCard(record),
                  _buildSectionTitle('跑步轨迹'),
                  _buildMapCard(),
                  if (status == 1) ...[
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _dangerColor,
                          side: BorderSide(color: _isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFECACA)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () => _audit(2),
                        child: const Text('作废该记录', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ] else if (status == 2 || status == 3 || status == 4 || status == 5 || status == 6) ...[
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                elevation: 0,
                                backgroundColor: _goldFill,
                                foregroundColor: const Color(0xFF111827),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () => _audit(1),
                              child: const Text('通过', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _dangerColor,
                                side: BorderSide(color: _isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFECACA)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () => _audit(2),
                              child: const Text('作废', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_faceChecks.isNotEmpty) ...[
                    _buildSectionTitle('人脸核验记录'),
                    ..._faceChecks.map((check) => _buildFaceCheckItem(check)),
                  ],
                  if (_appeals.isNotEmpty) ...[
                    _buildSectionTitle('申诉记录'),
                    ..._appeals.map((appeal) => _buildAppealItem(appeal)),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildSectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Text(
        text,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _primaryTextColor),
      ),
    );
  }

  Widget _buildMapCard() {
    // 起终点几乎重合时不做 CameraFit，否则会放大到只剩纯色瓦片的层级
    final tooShort = _latLngPoints.length > 1 &&
        (_latLngPoints.first.latitude - _latLngPoints.last.latitude).abs() <
            0.0002 &&
        (_latLngPoints.first.longitude - _latLngPoints.last.longitude).abs() <
            0.0002;
    return Container(
      decoration: _cardDecoration,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            SizedBox(
              height: 260,
              child: Stack(
                children: [
                  FlutterMap(
                    options: MapOptions(
                      // 卫星影像底图偏深，避免瓦片加载前闪白
                      backgroundColor: const Color(0xFF2B2F33),
                      initialCameraFit: _latLngPoints.length > 1 && !tooShort
                          ? CameraFit.bounds(
                              bounds: LatLngBounds.fromPoints(_latLngPoints),
                              padding: const EdgeInsets.all(40),
                              maxZoom: 15,
                            )
                          : null,
                      initialCenter: _latLngPoints.isNotEmpty ? _latLngPoints.first : const LatLng(39.9042, 116.4074),
                      initialZoom: tooShort ? 13 : 15,
                    ),
                    children: [
                      // 矢量底图在该区域只有约 10 级灰阶差，接近纯白，
                      // 只有卫星影像能看清建筑与道路
                      const MapTileLayer(
                        fadeIn: false,
                        style: MapTileStyle.satellite,
                      ),
                      if (_points.length > 1) AnimatedSpeedGradientPolyline(points: _points),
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
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Row(
                children: [
                  Container(width: 10, height: 10, decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle)),
                  const SizedBox(width: 4),
                  Text('慢', style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      height: 6,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        gradient: const LinearGradient(colors: [Colors.green, Colors.yellow, Colors.red]),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(width: 10, height: 10, decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle)),
                  const SizedBox(width: 4),
                  Text('快', style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFaceCheckItem(Map<String, dynamic> check) {
    final result = check['checkResult'];
    final passed = result == 1;
    final tone = passed ? (_isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A)) : _dangerColor;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: _cardDecoration,
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: tone.withOpacity(_isDark ? 0.2 : 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(passed ? Icons.check_rounded : Icons.close_rounded, color: tone, size: 17),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '核验时间 ${check['checkTime'] ?? '-'}',
                  style: TextStyle(fontSize: 13, color: _primaryTextColor),
                ),
                if (check['similarScore'] != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    '相似度 ${check['similarScore']}',
                    style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                  ),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: tone.withOpacity(_isDark ? 0.2 : 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              passed ? '通过' : '未通过',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: tone),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppealItem(Map<String, dynamic> appeal) {
    final status = appeal['status'];
    String statusText;
    Color statusColor;
    switch (status) {
      case 1:
        statusText = '已通过';
        statusColor = _isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
        break;
      case 2:
        statusText = '已驳回';
        statusColor = _dangerColor;
        break;
      default:
        statusText = '待处理';
        statusColor = _isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
    }
    final auditRemark = appeal['auditRemark'];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '申诉时间 ${appeal['createTime'] ?? '-'}',
                  style: TextStyle(fontSize: 13, color: _primaryTextColor),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(_isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('申诉内容：${appeal['content'] ?? '-'}', style: TextStyle(fontSize: 13, color: _primaryTextColor)),
          if (auditRemark != null && auditRemark.toString().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: _fieldColor, borderRadius: BorderRadius.circular(10)),
              child: Text('审核备注：$auditRemark', style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoCard(Map<String, dynamic> record) {
    final runStatus = _toInt(record['runStatus']) ?? 0;
    final statusColor = _statusColor(runStatus);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${record['studentName'] ?? '-'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _primaryTextColor),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(_isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _statusText(runStatus),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: _dividerColor),
          const SizedBox(height: 8),
          _buildRow('学生学号', '${record['studentNo'] ?? '-'}'),
          _buildRow('班级', record['className']?.toString() ?? '-'),
          _buildRow('开始时间', record['startTime']?.toString() ?? '-'),
          _buildRow('结束时间', record['endTime']?.toString() ?? '-'),
          _buildRow('里程', '${record['totalDistance']?.toString() ?? '-'} km'),
          _buildRow('时长', '${record['totalTime']?.toString() ?? '-'} 秒'),
          _buildRow('平均配速', _formatPace(record['avgSpeed'])),
          if (record['abnormalType'] != null)
            _buildRow('异常类型', record['abnormalType']?.toString()),
          if (_abnormalReasons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _warnColor.withOpacity(_isDark ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '系统判定原因',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _warnColor),
                  ),
                  const SizedBox(height: 6),
                  ..._abnormalReasons.map((reason) => Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline_rounded, color: _warnColor, size: 14),
                            const SizedBox(width: 4),
                            Expanded(child: Text(reason, style: TextStyle(fontSize: 12, height: 1.4, color: _warnColor))),
                          ],
                        ),
                      )),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(String label, String? value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(label, style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
          ),
          Expanded(
            child: Text(
              value ?? '-',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: _primaryTextColor),
            ),
          ),
        ],
      ),
    );
  }
}
