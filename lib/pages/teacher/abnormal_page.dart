import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/widgets/teacher/class_filter.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'record_detail_page.dart';

class TeacherAbnormalPage extends StatefulWidget {
  const TeacherAbnormalPage({super.key});

  @override
  State<TeacherAbnormalPage> createState() => _TeacherAbnormalPageState();
}

class _TeacherAbnormalPageState extends State<TeacherAbnormalPage> {
  List<Map<String, dynamic>> _records = [];
  bool _isLoading = false;
  int? _gradeYear;
  String? _className;

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  Future<void> _loadRecords() async {
    setState(() => _isLoading = true);
    try {
      final records = await ApiService.getTeacherAbnormalRecords(
        gradeYear: _gradeYear,
        className: _className,
        size: 200,
      );
      setState(() => _records = records);
    } catch (e) {
      EasyLoading.showError('获取异常记录失败: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  String _getStatusText(int status) {
    switch (status) {
      case 2: return '人脸失败';
      case 3: return '越界作废';
      case 4: return '异常作废';
      case 5: return '申诉中';
      case 6: return '记录异常';
      default: return '异常';
    }
  }

  Color _getStatusColor(int status) {
    if (_isDark) {
      switch (status) {
        case 2: return const Color(0xFFF87171);
        case 3: return const Color(0xFFFB923C);
        case 4: return const Color(0xFF9CA3AF);
        case 5: return const Color(0xFF60A5FA);
        case 6: return const Color(0xFFF87171);
        default: return const Color(0xFFFB923C);
      }
    }
    switch (status) {
      case 2: return const Color(0xFFDC2626);
      case 3: return const Color(0xFFEA580C);
      case 4: return const Color(0xFF6B7280);
      case 5: return const Color(0xFF2563EB);
      case 6: return const Color(0xFFDC2626);
      default: return const Color(0xFFEA580C);
    }
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);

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
      appBar: AppBar(
        title: const Text('异常记录'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: Column(
        children: [
          ClassFilter(
            initialGradeYear: _gradeYear,
            initialClassName: _className,
            onGradeYearChanged: (v) {
              _gradeYear = v;
              _loadRecords();
            },
            onClassNameChanged: (v) {
              _className = v;
              _loadRecords();
            },
          ),
          const SizedBox(height: 4),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadRecords,
              child: _records.isEmpty && !_isLoading
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: 240,
                          child: Center(
                            child: Text(
                              '暂无异常记录',
                              style: TextStyle(fontSize: 13, color: _secondaryTextColor),
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 110),
                      itemCount: _records.length,
                      itemBuilder: (context, index) {
                        final record = _records[index];
                        return _buildRecordItem(record);
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecordItem(Map<String, dynamic> record) {
    final status = record['runStatus'] ?? 0;
    final statusColor = _getStatusColor(status);
    final distance = double.tryParse(record['totalDistance']?.toString() ?? '0') ?? 0;
    return GestureDetector(
      onTap: () async {
        final result = await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => TeacherRecordDetailPage(record: record)),
        );
        if (result == true && mounted) _loadRecords();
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
                color: statusColor.withOpacity(_isDark ? 0.2 : 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.warning_amber_rounded, color: statusColor, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${record['studentName'] ?? '-'} · ${record['className'] ?? '-'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${record['startTime'] ?? '-'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '异常类型：${record['abnormalType'] ?? _getStatusText(status)} · ${distance.toStringAsFixed(2)} km',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: statusColor),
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
}
