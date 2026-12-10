import 'package:flutter/material.dart';
import 'package:smart_run_mobile/pages/student/home_page.dart';
import 'package:smart_run_mobile/pages/student/run_page.dart';
import 'package:smart_run_mobile/pages/student/profile_page.dart';
import 'package:smart_run_mobile/services/student/db_service.dart';
import 'package:smart_run_mobile/services/update_service.dart';

class StudentMainPage extends StatefulWidget {
  const StudentMainPage({super.key});

  @override
  State<StudentMainPage> createState() => _StudentMainPageState();
}

class _StudentMainPageState extends State<StudentMainPage> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      UpdateService.checkAndPrompt(context, silent: true);
    });
  }

  List<Widget> _pages = const [
    HomePage(),
    ProfilePage(embedded: true),
  ];

  void _onTap(int index) {
    setState(() => _currentIndex = index);
  }

  Future<void> _startRun() async {
    // 若存在正在进行的跑步会话，直接返回正在跑步的界面，避免重复开始
    final session = await DbService.getActiveRunSession();
    final runId = session?['run_id'] as int?;
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => runId != null
            ? RunPage(recoverRunId: runId, skipRecoveryConfirm: true)
            : const RunPage(),
      ),
    );
    if (!mounted) return;
    // 跑步结束返回首页时重建首页，立即拉取刚产生的跑步记录，
    // 否则 IndexedStack 内的首页状态不会重新加载，新纪录要手动下拉才出现。
    setState(() {
      _pages = [HomePage(key: UniqueKey()), const ProfilePage(embedded: true)];
    });
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _barColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _selectedColor => _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00);
  Color get _unselectedColor => _isDark ? Colors.white60 : const Color(0xFF9E9E9E);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _currentIndex,
        children: _pages,
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: SizedBox(
          height: 64 + 10,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomCenter,
            children: [
              Container(
                height: 64,
                decoration: BoxDecoration(
                  color: _barColor,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(_isDark ? 0.4 : 0.08),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(child: _buildNavItem(Icons.home_rounded, '首页', 0)),
                    const SizedBox(width: 72),
                    Expanded(child: _buildNavItem(Icons.person_outline_rounded, '我的', 1)),
                  ],
                ),
              ),
              Positioned(
                bottom: 14,
                child: GestureDetector(
                  onTap: _startRun,
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFD700),
                      shape: BoxShape.circle,
                      border: Border.all(color: _barColor, width: 4),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFFFD700).withOpacity(0.45),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.directions_run_rounded, color: Colors.black87, size: 26),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(IconData icon, String label, int index) {
    final selected = _currentIndex == index;
    final color = selected ? _selectedColor : _unselectedColor;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _onTap(index),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}
