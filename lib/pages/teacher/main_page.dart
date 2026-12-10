import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/update_service.dart';
import 'home_page.dart';
import 'records_page.dart';
import 'abnormal_page.dart';
import 'appeals_page.dart';
import 'profile_page.dart';

class TeacherMainPage extends StatefulWidget {
  const TeacherMainPage({super.key});

  @override
  State<TeacherMainPage> createState() => _TeacherMainPageState();
}

class _TeacherMainPageState extends State<TeacherMainPage> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      UpdateService.checkAndPrompt(context, silent: true);
    });
  }

  final List<Widget> _pages = const [
    TeacherHomePage(),
    TeacherRecordsPage(),
    TeacherAbnormalPage(),
    TeacherAppealsPage(),
    TeacherProfilePage(embedded: true),
  ];

  void _onTap(int index) {
    setState(() => _currentIndex = index);
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _barColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _selectedColor => _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00);
  Color get _unselectedColor => _isDark ? Colors.white60 : const Color(0xFF9E9E9E);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: _currentIndex, children: _pages),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: SizedBox(
          height: 64,
          child: Container(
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
                Expanded(child: _buildNavItem(Icons.fact_check_rounded, '记录', 1)),
                Expanded(child: _buildNavItem(Icons.warning_amber_rounded, '异常', 2)),
                Expanded(child: _buildNavItem(Icons.message_outlined, '申诉', 3)),
                Expanded(child: _buildNavItem(Icons.person_outline_rounded, '我的', 4)),
              ],
            ),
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
          Icon(icon, color: color, size: 23),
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
