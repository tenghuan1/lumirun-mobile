import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

/// 教师端统一的班级筛选器，风格与学生端一致。
class ClassFilter extends StatefulWidget {
  final int? initialGradeYear;
  final String? initialClassName;
  final ValueChanged<int?> onGradeYearChanged;
  final ValueChanged<String?> onClassNameChanged;

  const ClassFilter({
    super.key,
    this.initialGradeYear,
    this.initialClassName,
    required this.onGradeYearChanged,
    required this.onClassNameChanged,
  });

  @override
  State<ClassFilter> createState() => _ClassFilterState();
}

class _ClassFilterState extends State<ClassFilter> {
  List<Map<String, dynamic>> _classes = [];
  bool _loading = true;
  int? _selectedGradeYear;
  String? _selectedClassName;

  @override
  void initState() {
    super.initState();
    _selectedGradeYear = widget.initialGradeYear;
    _selectedClassName = widget.initialClassName;
    _loadClasses();
  }

  Future<void> _loadClasses() async {
    try {
      final classes = await ApiService.getTeacherClasses();
      if (mounted) {
        setState(() {
          _classes = classes;
          _loading = false;
        });
      }
    } catch (e) {
      EasyLoading.showError('获取班级失败: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  List<int> get _gradeYears {
    final years = _classes
        .map((c) => c['gradeYear'])
        .where((y) => y != null)
        .map((y) => y is int ? y : int.tryParse(y.toString()) ?? 0)
        .where((y) => y > 0)
        .toSet()
        .toList();
    years.sort((a, b) => b.compareTo(a));
    return years;
  }

  List<String> get _classNames {
    final names = _classes
        .where((c) => _selectedGradeYear == null || c['gradeYear'] == _selectedGradeYear)
        .map((c) => c['className']?.toString() ?? '')
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList();
    names.sort();
    return names;
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
        height: 48,
        child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          Expanded(child: _buildDropdown<int?>(
            value: _selectedGradeYear,
            hint: '年级',
            items: [null, ..._gradeYears],
            labelBuilder: (v) => v == null ? '全部年级' : '$v级',
            onChanged: (v) {
              setState(() {
                _selectedGradeYear = v;
                _selectedClassName = null;
              });
              widget.onGradeYearChanged(v);
              widget.onClassNameChanged(null);
            },
          )),
          const SizedBox(width: 12),
          Expanded(child: _buildDropdown<String?>(
            value: _selectedClassName,
            hint: '班级',
            items: [null, ..._classNames],
            labelBuilder: (v) => v ?? '全部班级',
            onChanged: (v) {
              setState(() => _selectedClassName = v);
              widget.onClassNameChanged(v);
            },
          )),
        ],
      ),
    );
  }

  Widget _buildDropdown<T>({
    required T value,
    required String hint,
    required List<T> items,
    required String Function(T) labelBuilder,
    required ValueChanged<T?> onChanged,
  }) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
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
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          value: value,
          hint: Text(hint, style: TextStyle(fontSize: 13, color: _secondaryTextColor)),
          icon: Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: _secondaryTextColor),
          dropdownColor: _cardColor,
          borderRadius: BorderRadius.circular(12),
          items: items.map((item) => DropdownMenuItem<T>(
            value: item,
            child: Text(
              labelBuilder(item),
              style: TextStyle(fontSize: 13, color: _primaryTextColor),
            ),
          )).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}
