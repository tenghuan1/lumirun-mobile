import 'package:flutter/material.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:smart_run_mobile/services/api_service.dart';

/// 我的成就（#12 激励留存）：连续打卡、徽章、排行榜。
class IncentivePage extends StatefulWidget {
  const IncentivePage({super.key});

  @override
  State<IncentivePage> createState() => _IncentivePageState();
}

class _IncentivePageState extends State<IncentivePage> {
  Map<String, dynamic> _incentives = {};
  List<Map<String, dynamic>> _leaderboard = [];
  String _period = 'week';
  String _scope = 'school';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final results = await Future.wait([
        ApiService.getStudentIncentives(),
        ApiService.getLeaderboard(period: _period, scope: _scope, limit: 20),
      ]);
      if (mounted) {
        setState(() {
          _incentives = results[0] as Map<String, dynamic>;
          _leaderboard = results[1] as List<Map<String, dynamic>>;
          _loading = false;
        });
      }
    } catch (e) {
      EasyLoading.showError('加载失败: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _switchPeriod(String period) async {
    setState(() => _period = period);
    try {
      final list = await ApiService.getLeaderboard(period: period, scope: _scope, limit: 20);
      if (mounted) setState(() => _leaderboard = list);
    } catch (e) {
      EasyLoading.showError('获取排行榜失败');
    }
  }

  Future<void> _switchScope(String scope) async {
    setState(() => _scope = scope);
    try {
      final list = await ApiService.getLeaderboard(period: _period, scope: scope, limit: 20);
      if (mounted) setState(() => _leaderboard = list);
    } catch (e) {
      EasyLoading.showError('获取排行榜失败');
    }
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);
  Color get _brandTextColor => _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00);
  Color get _goldFill => const Color(0xFFFFD700);

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final badges = (_incentives['badges'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的成就'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            _buildSummaryCard(),
            const SizedBox(height: 20),
            _buildSectionTitle('我的徽章'),
            const SizedBox(height: 8),
            if (badges.isEmpty)
              _buildEmptyHint('暂无徽章，完成更多跑步即可解锁')
            else
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.45,
                children: badges.map((b) => _buildBadgeCard(b)).toList(),
              ),
            const SizedBox(height: 20),
            Row(
              children: [
                _buildSectionTitle('校园排行榜'),
                const Spacer(),
                ...['week', 'month', 'semester'].map((p) {
                  final label = p == 'week' ? '周榜' : (p == 'month' ? '月榜' : '学期榜');
                  return Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _buildPill(label, _period == p, () => _switchPeriod(p)),
                  );
                }),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: ['school', 'grade', 'class'].map((s) {
                final label = s == 'school' ? '全校' : (s == 'grade' ? '年级' : '班级');
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _buildPill(label, _scope == s, () => _switchScope(s), subtle: true),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            if (_leaderboard.isEmpty)
              _buildEmptyHint('榜单暂无数据')
            else
              Container(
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
                child: Column(
                  children: [
                    for (var i = 0; i < _leaderboard.length; i++) ...[
                      if (i > 0)
                        Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: _dividerColor),
                      _buildRankRow(_leaderboard[i], i),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _secondaryTextColor),
    );
  }

  Widget _buildEmptyHint(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 28),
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
      child: Center(
        child: Text(text, style: TextStyle(fontSize: 13, color: _secondaryTextColor)),
      ),
    );
  }

  Widget _buildSummaryCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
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
        children: [
          _buildStat('${_incentives['streakDays'] ?? 0}', '天', '连续打卡'),
          _buildStatDivider(),
          _buildStat('${_incentives['totalRuns'] ?? 0}', '次', '累计跑步'),
          _buildStatDivider(),
          _buildStat('${_incentives['totalDistance'] ?? 0}', 'km', '累计里程'),
        ],
      ),
    );
  }

  Widget _buildStat(String value, String unit, String label) {
    return Expanded(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: _primaryTextColor),
              ),
              const SizedBox(width: 2),
              Text(unit, style: TextStyle(fontSize: 11, color: _secondaryTextColor)),
            ],
          ),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
        ],
      ),
    );
  }

  Widget _buildStatDivider() {
    return Container(width: 1, height: 32, color: _dividerColor);
  }

  Widget _buildBadgeCard(Map<String, dynamic> badge) {
    final earned = badge['earned'] == true;
    final iconColor = earned ? _brandTextColor : _secondaryTextColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: earned
                  ? _goldFill.withOpacity(_isDark ? 0.16 : 0.14)
                  : _dividerColor,
              shape: BoxShape.circle,
            ),
            child: Icon(
              earned ? Icons.emoji_events_rounded : Icons.lock_outline_rounded,
              color: iconColor,
              size: 19,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  badge['name']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: earned ? _primaryTextColor : _secondaryTextColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  badge['desc']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: _secondaryTextColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPill(String label, bool selected, VoidCallback onTap, {bool subtle = false}) {
    final Color bg;
    if (selected) {
      bg = subtle ? _goldFill.withOpacity(_isDark ? 0.2 : 0.16) : _goldFill;
    } else {
      bg = _isDark ? Colors.white10 : const Color(0xFFF0F1F4);
    }
    final Color textColor = selected
        ? (subtle ? _brandTextColor : const Color(0xFF111827))
        : _secondaryTextColor;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: textColor,
          ),
        ),
      ),
    );
  }

  Widget _buildRankRow(Map<String, dynamic> row, int index) {
    final rank = (row['rank'] as num?)?.toInt() ?? (index + 1);
    final top3 = rank <= 3;
    final name = row['name']?.toString() ?? '';
    final initial = name.isEmpty ? '?' : name.substring(0, 1);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: top3
                ? Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _goldFill.withOpacity(_isDark ? 0.18 : 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$rank',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _brandTextColor,
                      ),
                    ),
                  )
                : Text(
                    '$rank',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                  ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _goldFill.withOpacity(_isDark ? 0.16 : 0.14),
              shape: BoxShape.circle,
            ),
            child: Text(
              initial,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _brandTextColor),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
                ),
                if ('${row['className'] ?? ''}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '${row['className']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: _secondaryTextColor),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${row['totalDistance'] ?? 0} km',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
              ),
              const SizedBox(height: 2),
              Text(
                '${row['runCount'] ?? 0} 次',
                style: TextStyle(fontSize: 11, color: _secondaryTextColor),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
