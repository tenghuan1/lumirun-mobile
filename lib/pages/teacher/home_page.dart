import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'records_page.dart';
import 'abnormal_page.dart';
import 'appeals_page.dart';
import 'exemptions_page.dart';
import 'profile_page.dart';

class TeacherHomePage extends StatefulWidget {
  const TeacherHomePage({super.key});

  @override
  State<TeacherHomePage> createState() => _TeacherHomePageState();
}

class _TeacherHomePageState extends State<TeacherHomePage> {
  Map<String, dynamic> _teacherInfo = {};
  Map<String, dynamic> _stats = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    try {
      final info = await ApiService.getTeacherInfo();
      _teacherInfo = {'name': info.name, 'teacherNo': info.teacherNo, 'role': info.role};
      final records = await ApiService.getTeacherRecords(size: 200);
      final abnormal = await ApiService.getTeacherAbnormalRecords(size: 200);
      final appeals = await ApiService.getTeacherAppeals(size: 200);
      final pendingAppeals = appeals.where((a) => a['status'] == 0).length;
      _stats = {
        'totalRecords': records.length,
        'abnormalRecords': abnormal.length,
        'pendingAppeals': pendingAppeals,
      };
    } catch (e) {
      EasyLoading.showError('加载失败: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _navigateTo(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);
  Color get _brandTextColor => _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00);
  Color get _goldFill => const Color(0xFFFFD700);

  /// 快捷入口的主题色：浅色用深一点、深色用亮一点，保证图标对比度。
  Color _tone(int index) {
    switch (index) {
      case 1:
        return _isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
      case 2:
        return _isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
      case 3:
        return _isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488);
      case 4:
        return _isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
      default:
        return _brandTextColor;
    }
  }

  int get _pendingAppeals => _stats['pendingAppeals'] ?? 0;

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
    return Scaffold(
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _loadData,
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(child: _buildHeader()),
                    SliverToBoxAdapter(child: _buildStatsCard()),
                    SliverToBoxAdapter(child: _buildQuickActions()),
                    const SliverToBoxAdapter(child: SizedBox(height: 110)),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildHeader() {
    final name = (_teacherInfo['name'] ?? '教师').toString();
    final initial = name.isEmpty ? '师' : name.substring(0, 1);
    final role = _teacherInfo['role'] == 1 ? '管理员' : '教师';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Color(0xFFFFD700), shape: BoxShape.circle),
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
                  '工号 ${_teacherInfo['teacherNo'] ?? '-'} · $role',
                  style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.person_outline_rounded, color: _secondaryTextColor, size: 22),
            tooltip: '个人中心',
            onPressed: () => _navigateTo(const TeacherProfilePage()),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '今日概览',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _primaryTextColor),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _buildStatItem('记录总数', '${_stats['totalRecords'] ?? 0}', _brandTextColor)),
              Container(width: 1, height: 40, color: _dividerColor),
              Expanded(child: _buildStatItem('异常记录', '${_stats['abnormalRecords'] ?? 0}', _tone(1))),
              Container(width: 1, height: 40, color: _dividerColor),
              Expanded(child: _buildStatItem('待处理申诉', '${_stats['pendingAppeals'] ?? 0}', _tone(2))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String label, String value, Color valueColor) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: valueColor),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
      ],
    );
  }

  Widget _buildQuickActions() {
    final actions = <Map<String, dynamic>>[
      {'icon': Icons.fact_check_rounded, 'label': '跑步记录', 'desc': '查看学生跑步明细', 'page': const TeacherRecordsPage()},
      {'icon': Icons.warning_amber_rounded, 'label': '异常记录', 'desc': '处理人脸失败、越界等', 'page': const TeacherAbnormalPage()},
      {'icon': Icons.message_outlined, 'label': '申诉审核', 'desc': '审核学生提交的申诉', 'page': const TeacherAppealsPage()},
      {'icon': Icons.event_busy_outlined, 'label': '免测审核', 'desc': '审核伤病、其他等申请', 'page': const TeacherExemptionsPage()},
      {'icon': Icons.person_outline_rounded, 'label': '个人中心', 'desc': '账号与安全设置', 'page': const TeacherProfilePage()},
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              '快捷入口',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _secondaryTextColor),
            ),
          ),
          Container(
            decoration: _cardDecoration,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Column(
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) Divider(height: 1, indent: 64, color: _dividerColor),
                    _buildActionRow(actions[i], i),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionRow(Map<String, dynamic> action, int index) {
    final tone = _tone(index);
    final showBadge = index == 2 && _pendingAppeals > 0;
    return InkWell(
      onTap: () => _navigateTo(action['page'] as Widget),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: index == 0
                    ? _goldFill.withOpacity(_isDark ? 0.16 : 0.14)
                    : tone.withOpacity(_isDark ? 0.2 : 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(action['icon'] as IconData, color: tone, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    action['label'] as String,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    action['desc'] as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                  ),
                ],
              ),
            ),
            if (showBadge)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tone.withOpacity(_isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '待处理 $_pendingAppeals',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: tone),
                ),
              )
            else
              Icon(Icons.chevron_right_rounded, size: 20, color: _secondaryTextColor),
          ],
        ),
      ),
    );
  }
}
