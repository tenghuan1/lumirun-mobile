import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:smart_run_mobile/models/student/run.dart';
import 'package:smart_run_mobile/widgets/map_attribution.dart';
import 'package:smart_run_mobile/widgets/map_tile_layer.dart';

/// 跑步结束后的成绩详情页。
///
/// 替代原先的结果弹窗，展示轨迹、里程、时长、配速等完整数据。
class RunResultPage extends StatelessWidget {
  final RunRecord record;

  /// 本次跑步的轨迹点（WGS84），用于绘制路线。
  final List<LatLng> track;

  const RunResultPage({super.key, required this.record, this.track = const []});

  static const Color _gold = Color(0xFFFFD700);

  @override
  Widget build(BuildContext context) {
    final p = _Palette.of(context);
    final distanceKm = record.totalDistance ?? 0;
    final seconds = record.totalTime ?? 0;
    final paceSeconds = distanceKm > 0.01 ? (seconds / distanceKm).round() : 0;
    // 无体重数据，按常见跑步能耗系数估算，界面标注为估算值
    final kcal = (distanceKm * 60).round();

    final valid = record.runStatus == 1;
    final pending = record.runStatus == 5;
    final statusText = valid
        ? '成绩有效'
        : pending
            ? '待人工复核'
            : (record.abnormalType ?? '成绩无效');
    final statusColor = valid
        ? p.success
        : pending
            ? p.warning
            : p.danger;

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(Icons.close_rounded, color: p.primaryText),
                  ),
                  Expanded(
                    child: Text(
                      '跑步完成',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: p.primaryText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildMap(p, statusText, statusColor),
                    const SizedBox(height: 18),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          distanceKm.toStringAsFixed(2),
                          style: TextStyle(
                            fontSize: 54,
                            height: 1,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                            color: p.primaryText,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '公里',
                          style: TextStyle(fontSize: 14, color: p.secondaryText),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _buildPrimaryStats(p, seconds, paceSeconds, kcal),
                    if (!valid) ...[
                      const SizedBox(height: 14),
                      _buildAbnormalBanner(p, statusText),
                    ],
                    const SizedBox(height: 16),
                    _buildDetailGrid(p, paceSeconds),
                    const SizedBox(height: 12),
                    Text(
                      '卡路里为估算值，仅供参考',
                      style: TextStyle(fontSize: 12, color: p.secondaryText),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: const Color(0xFF1A1400),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(25),
                    ),
                  ),
                  child: const Text(
                    '完 成',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMap(_Palette p, String statusText, Color statusColor) {
    // 起终点几乎重合（GPS 未定位、原地跑）时，CameraFit 会把地图放大到
    // 16 级以上，该层级只有纯色瓦片，整张卡片看起来像一块灰板；
    // 此时改为固定 13 级，展示跑动位置周边的街区与路网。
    final tooShort = track.length > 1 &&
        (track.first.latitude - track.last.latitude).abs() < 0.0002 &&
        (track.first.longitude - track.last.longitude).abs() < 0.0002;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 240,
        width: double.infinity,
        child: Stack(
          children: [
            Positioned.fill(
              child: track.length > 1
                  ? FlutterMap(
                      options: MapOptions(
                        // 卫星影像：天地图矢量底图在本区域只有约 10 级灰阶差
                        // （底色 240、建筑 250、道路 255），放大后仍是白纸，
                        // 提高对比度也无法产生可辨要素，只有影像能看清。
                        // 无轨迹时不做 bounds 自适应，固定 16 级看起点周边：
                        // 13 级卫星影像每像素约 19 米，放大到卡片高度会糊成一片灰。
                        backgroundColor: const Color(0xFF2B2F33),
                        initialCameraFit: tooShort
                            ? null
                            : CameraFit.bounds(
                                bounds: LatLngBounds.fromPoints(track),
                                padding: const EdgeInsets.all(38),
                                // 短距离轨迹若按容器铺满会放大到 18 级，
                                // 该层级只有建筑轮廓没有路网，整张图发白看不清
                                maxZoom: 15,
                              ),
                        initialCenter: track.first,
                        initialZoom: tooShort ? 16 : 15,
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.none,
                        ),
                      ),
                      children: [
                        // 卫星影像 + 影像注记：矢量底图在该区域要素过浅，
                        // 实测放大后接近纯白，无法辨认建筑与道路
                        const MapTileLayer(
                          fadeIn: false,
                          style: MapTileStyle.satellite,
                        ),
                        PolylineLayer(
                          polylines: [
                            // 卫星影像偏深，用黑色描边 + 高亮金色主线
                            Polyline(
                              points: track,
                              strokeWidth: 13,
                              color: Colors.black.withOpacity(0.45),
                            ),
                            Polyline(
                              points: track,
                              strokeWidth: 7,
                              color: const Color(0xFFFFD400),
                            ),
                          ],
                        ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: track.first,
                              width: 30,
                              height: 30,
                              child: _dot(p, p.success),
                            ),
                            Marker(
                              point: track.last,
                              width: 30,
                              height: 30,
                              child: _dot(p, p.danger),
                            ),
                          ],
                        ),
                        const MapAttribution(),
                      ],
                    )
                  : Container(
                      color: p.card,
                      alignment: Alignment.center,
                      child: Text(
                        '轨迹已提交，暂无可绘制的点位',
                        style: TextStyle(fontSize: 13, color: p.secondaryText),
                      ),
                    ),
            ),
            // 版本水印：用于核对设备上实际运行的包版本，便于定位“以为已更新”的问题
            Positioned(
              left: 8,
              bottom: 8,
              child: FutureBuilder<PackageInfo>(
                future: PackageInfo.fromPlatform(),
                builder: (context, snap) {
                  if (!snap.hasData) return const SizedBox.shrink();
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.75),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'v${snap.data!.version}+${snap.data!.buildNumber}',
                      style:
                          const TextStyle(fontSize: 9, color: Colors.black87),
                    ),
                  );
                },
              ),
            ),
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.55),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: statusColor.withOpacity(0.5)),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dot(_Palette p, Color color) {
    return Container(
      decoration: BoxDecoration(
        color: p.bg,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 3),
      ),
    );
  }

  Widget _buildPrimaryStats(
      _Palette p, int seconds, int paceSeconds, int kcal) {
    final items = [
      ('总时长', _fmtDuration(seconds)),
      ('平均配速', paceSeconds > 0 ? _fmtPace(paceSeconds) : '--'),
      ('千卡', '$kcal'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Container(width: 1, height: 32, color: p.divider),
            Expanded(
              child: Column(
                children: [
                  Text(
                    items[i].$2,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                      color: p.primaryText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    items[i].$1,
                    style: TextStyle(fontSize: 12, color: p.secondaryText),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAbnormalBanner(_Palette p, String reason) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: p.danger.withOpacity(0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.danger.withOpacity(0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: p.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '本次成绩未通过校验：$reason\n如有异议可联系体育老师申请复核。',
              style: TextStyle(fontSize: 13, height: 1.5, color: p.primaryText),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailGrid(_Palette p, int paceSeconds) {
    final cells = [
      // 学生更习惯看配速，平均速度统一折算成每公里用时
      ('平均速度', paceSeconds > 0 ? _fmtPace(paceSeconds) : '--'),
      ('开始时间', _fmtClock(record.startTime)),
      ('结束时间', record.endTime != null ? _fmtClock(record.endTime!) : '--'),
      ('记录编号', '#${record.id}'),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          for (var i = 0; i < cells.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: _detailCell(p, cells[i].$1, cells[i].$2)),
                const SizedBox(width: 12),
                Expanded(child: _detailCell(p, cells[i + 1].$1, cells[i + 1].$2)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailCell(_Palette p, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: p.secondaryText)),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: p.primaryText,
          ),
        ),
      ],
    );
  }

  String _fmtDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _fmtPace(int secondsPerKm) {
    final m = secondsPerKm ~/ 60;
    final s = secondsPerKm % 60;
    return "$m'${s.toString().padLeft(2, '0')}\"";
  }

  /// 起止时间统一显示为「时:分」。
  /// 服务端可能返回 yyyy-MM-dd HH:mm:ss，也可能是 ISO 的 yyyy-MM-ddTHH:mm:ss。
  String _fmtClock(String time) {
    final parsed = DateTime.tryParse(time);
    if (parsed != null) {
      final local = parsed.isUtc ? parsed.toLocal() : parsed;
      final h = local.hour.toString().padLeft(2, '0');
      final m = local.minute.toString().padLeft(2, '0');
      return '$h:$m';
    }
    final parts = time.replaceFirst('T', ' ').split(' ');
    if (parts.length >= 2) {
      final hm = parts[1].split(':');
      if (hm.length >= 2) return '${hm[0]}:${hm[1]}';
    }
    return time;
  }
}

/// 成绩页配色：跟随应用浅色/深色主题。
class _Palette {
  final Color bg;
  final Color card;
  final Color divider;
  final Color primaryText;
  final Color secondaryText;
  final Color success;
  final Color warning;
  final Color danger;

  const _Palette({
    required this.bg,
    required this.card,
    required this.divider,
    required this.primaryText,
    required this.secondaryText,
    required this.success,
    required this.warning,
    required this.danger,
  });

  factory _Palette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark
        ? const _Palette(
            bg: Color(0xFF0F1116),
            card: Color(0xFF1A1D24),
            divider: Color(0x1FFFFFFF),
            primaryText: Colors.white,
            secondaryText: Colors.white60,
            success: Color(0xFF4ADE80),
            warning: Color(0xFFFBBF24),
            danger: Color(0xFFF87171),
          )
        : const _Palette(
            bg: Color(0xFFF7F8FA),
            card: Colors.white,
            divider: Color(0xFFF0F1F4),
            primaryText: Color(0xFF111827),
            secondaryText: Color(0xFF6B7280),
            success: Color(0xFF16A34A),
            warning: Color(0xFFD97706),
            danger: Color(0xFFDC2626),
          );
  }
}
