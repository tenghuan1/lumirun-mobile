import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/widgets/teacher/class_filter.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'record_detail_page.dart';

class TeacherRecordsPage extends StatefulWidget {
  const TeacherRecordsPage({super.key});

  @override
  State<TeacherRecordsPage> createState() => _TeacherRecordsPageState();
}

class _TeacherRecordsPageState extends State<TeacherRecordsPage> {
  List<Map<String, dynamic>> _records = [];
  int _page = 1;
  bool _isLoading = false;
  int? _gradeYear;
  String? _className;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  Future<void> _loadRecords({bool refresh = false}) async {
    if (refresh) _page = 1;
    setState(() => _isLoading = true);
    try {
      final records = await ApiService.getTeacherRecords(
        gradeYear: _gradeYear,
        className: _className,
        studentName: _searchController.text.trim().isEmpty ? null : _searchController.text.trim(),
        page: _page,
        size: 20,
      );
      setState(() {
        if (_page == 1) {
          _records = records;
        } else {
          _records.addAll(records);
        }
      });
    } catch (e) {
      EasyLoading.showError('获取记录失败: $e');
    } finally {
      setState(() => _isLoading = false);
    }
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
  Color get _fieldColor => _isDark ? Colors.white10 : const Color(0xFFF5F6FA);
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('跑步记录'),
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
              _loadRecords(refresh: true);
            },
            onClassNameChanged: (v) {
              _className = v;
              _loadRecords(refresh: true);
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _searchController,
              style: TextStyle(fontSize: 14, color: _primaryTextColor),
              decoration: InputDecoration(
                hintText: '搜索学生姓名',
                hintStyle: TextStyle(fontSize: 13, color: _secondaryTextColor),
                prefixIcon: Icon(Icons.search_rounded, size: 19, color: _secondaryTextColor),
                filled: true,
                fillColor: _fieldColor,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: const BorderSide(color: Color(0xFFFFD700), width: 1.2),
                ),
              ),
              onSubmitted: (_) => _loadRecords(refresh: true),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _loadRecords(refresh: true),
              child: _records.isEmpty && !_isLoading
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: 240,
                          child: Center(
                            child: Text(
                              '暂无跑步记录',
                              style: TextStyle(fontSize: 13, color: _secondaryTextColor),
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 110),
                      itemCount: _records.length + 1,
                      itemBuilder: (context, index) {
                        if (index == _records.length) {
                          return _isLoading
                              ? const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(strokeWidth: 2)))
                              : Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Center(
                                    child: TextButton(
                                      onPressed: () {
                                        setState(() => _page++);
                                        _loadRecords();
                                      },
                                      style: TextButton.styleFrom(foregroundColor: _brandTextColor),
                                      child: const Text('加载更多', style: TextStyle(fontSize: 13)),
                                    ),
                                  ),
                                );
                        }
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
    final time = int.tryParse(record['totalTime']?.toString() ?? '0') ?? 0;
    return GestureDetector(
      onTap: () async {
        final result = await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => TeacherRecordDetailPage(record: record)),
        );
        if (result == true && mounted) _loadRecords(refresh: true);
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
                    '${distance.toStringAsFixed(2)} km · ${_formatTime(time)}',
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
