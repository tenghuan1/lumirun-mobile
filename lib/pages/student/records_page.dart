import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'record_detail_page.dart';

class RecordsPage extends StatefulWidget {
  const RecordsPage({super.key});

  @override
  State<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends State<RecordsPage> {
  List<Map<String, dynamic>> _records = [];
  int _page = 1;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  Future<void> _loadRecords() async {
    setState(() => _isLoading = true);
    try {
      final records = await ApiService.getStudentRecords(_page, 20);
      setState(() {
        if (_page == 1) {
          _records = records;
        } else {
          _records.addAll(records);
        }
      });
    } catch (e) {
      EasyLoading.showError('获取记录失败');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _brandTextColor => _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00);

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

  int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? 0;
  }

  double _parseDouble(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0;
  }

  DateTime? _parseStart(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString().trim());
  }

  /// 取 "2025-11-28 18:02:33" 中的 "11-28 18:02"
  String _formatDate(dynamic value) {
    final s = (value ?? '').toString();
    if (s.length >= 16) return s.substring(5, 16).replaceFirst('T', ' ');
    return s;
  }

  String _formatDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$m:$ss';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('跑步记录'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: _isLoading && _records.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _records.isEmpty
              ? _buildEmpty()
              : _buildRecordList(),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: const Color(0xFFFFD700).withOpacity(_isDark ? 0.16 : 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.directions_run_rounded, color: _brandTextColor, size: 34),
          ),
          const SizedBox(height: 16),
          Text('还没有跑步记录', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _primaryTextColor)),
          const SizedBox(height: 6),
          Text('完成一次跑步后，记录会出现在这里', style: TextStyle(fontSize: 13, color: _secondaryTextColor)),
        ],
      ),
    );
  }

  Widget _buildRecordList() {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final record in _records) {
      final start = _parseStart(record['startTime']);
      final key = start == null ? '' : '${start.year}-${start.month}';
      grouped.putIfAbsent(key, () => []).add(record);
    }

    final items = <Object>[];
    grouped.forEach((key, list) {
      items.add(key);
      items.addAll(list);
    });

    return ListView.builder(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      itemCount: items.length + 1,
      itemBuilder: (context, index) {
        if (index == items.length) {
          return _buildLoadMore();
        }
        final item = items[index];
        if (item is String) {
          final list = grouped[item]!;
          final totalKm = list.fold<double>(0, (sum, r) => sum + _parseDouble(r['totalDistance']));
          final label = item.isEmpty
              ? '时间未知'
              : '${int.tryParse(item.split('-').last) ?? ''} 月 · ${list.length} 次 · ${totalKm.toStringAsFixed(1)} km';
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Text(
              label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _secondaryTextColor),
            ),
          );
        }
        return _buildRecordItem(item as Map<String, dynamic>);
      },
    );
  }

  Widget _buildLoadMore() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: OutlinedButton(
        onPressed: () {
          setState(() => _page++);
          _loadRecords();
        },
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(double.infinity, 44),
          side: BorderSide(color: _isDark ? Colors.white24 : const Color(0xFFE5E7EB)),
          foregroundColor: _secondaryTextColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: const Text('加载更多记录', style: TextStyle(fontSize: 14)),
      ),
    );
  }

  Widget _buildRecordItem(Map<String, dynamic> record) {
    final status = _parseInt(record['runStatus']);
    final distance = _parseDouble(record['totalDistance']);
    final duration = _formatDuration(_parseInt(record['totalTime']));
    final statusColor = _getStatusColor(status);

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => RecordDetailPage(record: record)),
        );
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _cardColor,
          borderRadius: BorderRadius.circular(14),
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
                color: const Color(0xFFFFD700).withOpacity(_isDark ? 0.16 : 0.14),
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
                    _formatDate(record['startTime']),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${distance.toStringAsFixed(2)} km · $duration',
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
}
