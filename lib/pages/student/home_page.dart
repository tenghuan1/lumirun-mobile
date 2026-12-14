import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/models/student/user.dart';
import 'package:smart_run_mobile/pages/student/profile_page.dart';
import 'package:smart_run_mobile/pages/student/record_detail_page.dart';
import 'package:smart_run_mobile/pages/student/records_page.dart';
import 'package:smart_run_mobile/pages/student/run_page.dart';
import 'package:smart_run_mobile/services/student/db_service.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  StudentInfo? _studentInfo;
  List<Map<String, dynamic>> _records = [];
  Map<String, dynamic> _runPlan = {};
  List<Map<String, dynamic>> _trend = [];
  double _weeklyDistance = 0;
  double _totalDistance = 0;
  bool _loading = true;
  String _filter = 'all';
  Map<String, dynamic>? _activeRun;
  Timer? _activeRunTimer;

  final List<Map<String, String>> _filters = [
    {'key': 'year', 'label': '本年度'},
    {'key': 'semester', 'label': '本学期'},
    {'key': 'week', 'label': '七天内'},
    {'key': 'all', 'label': '所有'},
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
    _checkActiveRun();
    _startActiveRunTimer();
  }

  @override
  void dispose() {
    _activeRunTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkActiveRun() async {
    final session = await DbService.getActiveRunSession();
    if (mounted) {
      setState(() => _activeRun = session);
    }
  }

  void _startActiveRunTimer() {
    _activeRunTimer?.cancel();
    _activeRunTimer = Timer.periodic(const Duration(seconds: 1), (_) => _checkActiveRun());
  }

  int _calcActiveRunElapsed() {
    if (_activeRun == null) return 0;
    var elapsed = _activeRun!['elapsed_seconds'] as int? ?? 0;
    final status = _activeRun!['status'] as int? ?? 0;
    if (status == 0) {
      final updatedAt = _activeRun!['updated_at'] as int?;
      if (updatedAt != null) {
        final drift = (DateTime.now().millisecondsSinceEpoch - updatedAt) ~/ 1000;
        if (drift > 0) elapsed += drift;
      }
    }
    return elapsed;
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    try {
      final info = await ApiService.getStudentInfo();
      final records = await ApiService.getStudentRecords(1, 50, filter: _filter);
      final runPlan = await ApiService.getStudentRunPlan();
      List<Map<String, dynamic>> trend = [];
      try {
        trend = await ApiService.getStudentTrend();
      } catch (_) {
        // 趋势数据失败不影响首页其他内容展示
      }
      double weekly = 0;
      double total = 0;
      final now = DateTime.now();
      final weekStart = now.subtract(Duration(days: now.weekday - 1));
      for (final r in records) {
        final dist = _parseDouble(r['totalDistance']);
        if (dist != null && r['runStatus'] == 1) {
          total += dist;
          final start = DateTime.tryParse(r['startTime']?.toString() ?? '');
          if (start != null &&
              start.isAfter(weekStart.subtract(const Duration(days: 1))) &&
              start.year == now.year) {
            weekly += dist;
          }
        }
      }
      setState(() {
        _studentInfo = info;
        _records = records;
        _runPlan = runPlan;
        _trend = trend;
        _weeklyDistance = weekly;
        _totalDistance = total;
        _loading = false;
      });
    } catch (e) {
      EasyLoading.showError('获取信息失败: $e');
      setState(() => _loading = false);
    }
  }

  Future<void> _changeFilter(String filter) async {
    setState(() => _filter = filter);
    await _loadData();
  }

  double? _parseDouble(dynamic value) {
    if (value == null) return null;
    return double.tryParse(value.toString());
  }

  int _parseInt(dynamic value) {
    if (value == null) return 0;
    return int.tryParse(value.toString()) ?? 0;
  }

  String _getStatusText(int status) {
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

  Color _getStatusColor(int status) {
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

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);
  Color get _brandTextColor => _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00);
  Color get _goldFill => const Color(0xFFFFD700);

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
    final visibleRecords = _records.take(5).toList();
    return Scaffold(
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _loadData,
                child: CustomScrollView(
                  slivers: [
                    if (_activeRun != null) SliverToBoxAdapter(child: _buildRunningBar()),
                    SliverToBoxAdapter(child: _buildHeader()),
                    SliverToBoxAdapter(child: _buildStatsCard()),
                    SliverToBoxAdapter(child: _buildPlanCard()),
                    SliverToBoxAdapter(child: _buildTrendCard()),
                    SliverToBoxAdapter(child: _buildFilterBar()),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 8, 0),
                        child: Row(
                          children: [
                            Text(
                              '最近跑步',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _primaryTextColor),
                            ),
                            const Spacer(),
                            if (_records.isNotEmpty)
                              TextButton(
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const RecordsPage()),
                                ),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  minimumSize: const Size(0, 32),
                                  foregroundColor: _secondaryTextColor,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('全部记录', style: TextStyle(fontSize: 12)),
                                    Icon(Icons.chevron_right_rounded, size: 16),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    visibleRecords.isEmpty
                        ? SliverToBoxAdapter(
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(32),
                                child: Text(
                                  '暂无跑步记录',
                                  style: TextStyle(fontSize: 13, color: _secondaryTextColor),
                                ),
                              ),
                            ),
                          )
                        : SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => _buildRecordItem(visibleRecords[index]),
                              childCount: visibleRecords.length,
                            ),
                          ),
                    const SliverToBoxAdapter(child: SizedBox(height: 110)),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildHeader() {
    final name = _studentInfo?.name ?? '同学';
    final initial = name.isEmpty ? '同' : name.substring(0, 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFFFD700),
              shape: BoxShape.circle,
            ),
            child: Text(
              initial,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF111827)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: _primaryTextColor),
                ),
                const SizedBox(height: 4),
                Text(
                  _studentInfo?.className ?? '智慧校园',
                  style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.person_outline_rounded, color: _secondaryTextColor, size: 22),
            tooltip: '个人中心',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProfilePage()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRunningBar() {
    final runId = _activeRun!['run_id'] as int?;
    final distanceMeters = (_activeRun!['distance_meters'] as num?)?.toDouble() ?? 0.0;
    final elapsedSeconds = _calcActiveRunElapsed();
    final status = _activeRun!['status'] as int? ?? 0;
    final isPaused = status == 1;
    final isFaceCheckPaused = status == 2;

    final String barText;
    final Color iconColor;
    if (isFaceCheckPaused) {
      barText = '人脸核验失败 · 点击重新核验后继续';
      iconColor = Colors.red;
    } else if (isPaused) {
      barText = '跑步已暂停 · 点击继续';
      iconColor = Colors.orange;
    } else {
      barText = '正在跑步 · 点击继续';
      iconColor = Colors.green;
    }

    return GestureDetector(
      onTap: () async {
        if (runId == null) return;
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => RunPage(recoverRunId: runId, skipRecoveryConfirm: true)),
        );
        if (!mounted) return;
        // 从跑步页返回后重新拉取数据，直接展示刚结束的跑步记录
        await _loadData();
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        padding: const EdgeInsets.all(14),
        decoration: _cardDecoration,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: iconColor.withOpacity(_isDark ? 0.2 : 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.directions_run_rounded, color: iconColor, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    barText,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${(distanceMeters / 1000.0).toStringAsFixed(2)} km · ${_formatTime(elapsedSeconds)}',
                    style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: _secondaryTextColor),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration,
      child: Row(
        children: [
          Expanded(
            child: _buildOverviewStat('本周跑量', _weeklyDistance),
          ),
          Container(width: 1, height: 44, color: _dividerColor),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 16),
              child: _buildOverviewStat('总里程', _totalDistance),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewStat(String label, double value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value.toStringAsFixed(2),
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: _primaryTextColor),
            ),
            const SizedBox(width: 3),
            Text('km', style: TextStyle(fontSize: 11, color: _secondaryTextColor)),
          ],
        ),
      ],
    );
  }

  Widget _buildPlanCard() {
    // 学期计划：服务端按当前学期（春季 2-7 月 / 秋季 9 月-次年 1 月）下发标签与目标总里程
    final semesterLabel = _runPlan['semesterLabel']?.toString() ?? '本学期';
    final targetDistance = _parseDouble(_runPlan['targetDistance']) ?? 0;
    final completedDistance = _parseDouble(_runPlan['completedDistance']) ?? 0;
    final remainingDistance = _parseDouble(_runPlan['remainingDistance']) ??
        math.max(0.0, targetDistance - completedDistance);
    final minDistance = _parseDouble(_runPlan['minDistancePerRun']) ?? 1.0;
    final progress = targetDistance > 0
        ? (completedDistance / targetDistance).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$semesterLabel跑步计划',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _primaryTextColor),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _goldFill.withOpacity(_isDark ? 0.2 : 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '单次≥${minDistance.toStringAsFixed(1)}km',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _brandTextColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _buildPlanItem('目标里程', '${targetDistance.toStringAsFixed(1)} km')),
              Container(width: 1, height: 28, color: _dividerColor),
              Expanded(child: _buildPlanItem('已完成', '${completedDistance.toStringAsFixed(1)} km')),
              Container(width: 1, height: 28, color: _dividerColor),
              Expanded(child: _buildPlanItem('还差', '${remainingDistance.toStringAsFixed(1)} km')),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: _dividerColor,
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFFD700)),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '已完成 ${(progress * 100).toStringAsFixed(0)}%',
                style: TextStyle(fontSize: 12, color: _secondaryTextColor),
              ),
              const Spacer(),
              Text(
                progress >= 1 ? '本学期已达标' : '按本学期有效跑步累计',
                style: TextStyle(fontSize: 12, color: _secondaryTextColor),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPlanItem(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _primaryTextColor),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
      ],
    );
  }

  /// 近 N 周跑量柱状图（无第三方图表依赖，轻量绘制）
  Widget _buildTrendCard() {
    if (_trend.isEmpty) return const SizedBox(height: 8);
    double maxD = 1;
    double total = 0;
    for (final t in _trend) {
      final d = (t['distance'] as num?)?.toDouble() ?? 0;
      total += d;
      if (d > maxD) maxD = d;
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('近 ${_trend.length} 周跑量',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _primaryTextColor)),
              Text('合计 ${total.toStringAsFixed(1)} km',
                  style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: _trend.map((t) {
                final d = (t['distance'] as num?)?.toDouble() ?? 0;
                final h = 62 * (d / maxD);
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(d > 0 ? d.toStringAsFixed(0) : '',
                            style: TextStyle(fontSize: 9, color: _secondaryTextColor)),
                        const SizedBox(height: 2),
                        Container(
                          height: math.max(h, 2),
                          decoration: BoxDecoration(
                            color: d > 0
                                ? (_isDark ? const Color(0xFFFFD700) : const Color(0xFFE9B500))
                                : _dividerColor,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('${t['label'] ?? ''}',
                            style: TextStyle(fontSize: 9, color: _secondaryTextColor)),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Row(
        children: _filters.map((f) {
          final selected = _filter == f['key'];
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: GestureDetector(
                onTap: () => _changeFilter(f['key']!),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: selected
                        ? _goldFill
                        : (_isDark ? Colors.white10 : const Color(0xFFF0F1F4)),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    f['label']!,
                    style: TextStyle(
                      color: selected ? const Color(0xFF111827) : _secondaryTextColor,
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildRecordItem(Map<String, dynamic> record) {
    final status = _parseInt(record['runStatus']);
    final distance = _parseDouble(record['totalDistance']) ?? 0;
    final time = _parseInt(record['totalTime']);
    final start = record['startTime']?.toString() ?? '';
    final statusColor = _getStatusColor(status);
    final dateText = start.length > 16 ? start.substring(0, 16).replaceFirst('T', ' ') : start;
    final speed = distance > 0 && time > 0 ? (distance / (time / 3600)).toStringAsFixed(1) : '0.0';
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => RecordDetailPage(record: record)),
        );
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        padding: const EdgeInsets.all(12),
        decoration: _cardDecoration,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: _goldFill.withOpacity(_isDark ? 0.16 : 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.route_rounded, color: _brandTextColor, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dateText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${distance.toStringAsFixed(2)} km · ${_formatTime(time)} · $speed km/h',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                  ),
                ],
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
                _getStatusText(status),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: statusColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m分${s.toString().padLeft(2, '0')}秒';
  }
}
