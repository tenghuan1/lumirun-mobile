import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/widgets/app_dialog.dart';
import 'package:smart_run_mobile/widgets/teacher/class_filter.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

class TeacherAppealsPage extends StatefulWidget {
  const TeacherAppealsPage({super.key});

  @override
  State<TeacherAppealsPage> createState() => _TeacherAppealsPageState();
}

class _TeacherAppealsPageState extends State<TeacherAppealsPage> {
  List<Map<String, dynamic>> _appeals = [];
  bool _isLoading = false;
  int? _gradeYear;
  String? _className;
  int? _status;

  @override
  void initState() {
    super.initState();
    _loadAppeals();
  }

  Future<void> _loadAppeals() async {
    setState(() => _isLoading = true);
    try {
      final appeals = await ApiService.getTeacherAppeals(
        gradeYear: _gradeYear,
        className: _className,
        status: _status,
        size: 200,
      );
      setState(() => _appeals = appeals);
    } catch (e) {
      EasyLoading.showError('获取申诉失败: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  String _getStatusText(int? status) {
    switch (status) {
      case 0: return '待处理';
      case 1: return '已通过';
      case 2: return '已驳回';
      default: return '未知';
    }
  }

  Color _getStatusColor(int? status) {
    if (_isDark) {
      switch (status) {
        case 0: return const Color(0xFFFBBF24);
        case 1: return const Color(0xFF4ADE80);
        case 2: return const Color(0xFFF87171);
        default: return const Color(0xFF9CA3AF);
      }
    }
    switch (status) {
      case 0: return const Color(0xFFD97706);
      case 1: return const Color(0xFF16A34A);
      case 2: return const Color(0xFFDC2626);
      default: return const Color(0xFF6B7280);
    }
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);
  Color get _fieldColor => _isDark ? Colors.white10 : const Color(0xFFF5F6FA);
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

  Future<void> _auditAppeal(Map<String, dynamic> appeal, int action) async {
    final remarkController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: action == 1 ? '通过申诉' : '驳回申诉',
        message: action == 1 ? '确认通过该学生的申诉？' : '确认驳回该申诉？',
        content: TextField(
          controller: remarkController,
          decoration: const InputDecoration(hintText: '备注（可选）', border: OutlineInputBorder()),
        ),
        actions: [
          appDialogActionRow([
            appDialogButton(ctx, '取消', onTap: () => Navigator.pop(ctx, false)),
            appDialogButton(
              ctx,
              action == 1 ? '通过' : '驳回',
              style: action == 1 ? AppDialogActionStyle.primary : AppDialogActionStyle.danger,
              onTap: () => Navigator.pop(ctx, true),
            ),
          ]),
        ],
      ),
    );
    if (confirmed != true) return;

    EasyLoading.show(status: '处理中...');
    try {
      final appealId = appeal['appealId'];
      if (appealId == null) {
        EasyLoading.showError('申诉 ID 无效');
        return;
      }
      await ApiService.auditAppeal(appealId, action, remarkController.text.trim());
      EasyLoading.showSuccess('操作成功');
      _loadAppeals();
    } catch (e) {
      EasyLoading.showError('操作失败: $e');
    } finally {
      EasyLoading.dismiss();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('申诉审核'),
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
              _loadAppeals();
            },
            onClassNameChanged: (v) {
              _className = v;
              _loadAppeals();
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                _buildStatusChip(null, '全部'),
                const SizedBox(width: 8),
                _buildStatusChip(0, '待处理'),
                const SizedBox(width: 8),
                _buildStatusChip(1, '已通过'),
                const SizedBox(width: 8),
                _buildStatusChip(2, '已驳回'),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadAppeals,
              child: _appeals.isEmpty && !_isLoading
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: 240,
                          child: Center(
                            child: Text(
                              '暂无申诉记录',
                              style: TextStyle(fontSize: 13, color: _secondaryTextColor),
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 110),
                      itemCount: _appeals.length,
                      itemBuilder: (context, index) {
                        final appeal = _appeals[index];
                        return _buildAppealItem(appeal);
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip(int? value, String label) {
    final selected = _status == value;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          _status = value;
          _loadAppeals();
        },
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? _goldFill : _fieldColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? const Color(0xFF111827) : _secondaryTextColor,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAppealItem(Map<String, dynamic> appeal) {
    final status = appeal['status'] as int?;
    final statusColor = _getStatusColor(status);
    final remark = appeal['remark'];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${appeal['studentName'] ?? '-'} · ${appeal['className'] ?? '-'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _primaryTextColor),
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
          const SizedBox(height: 8),
          Text('申诉时间 ${appeal['createTime'] ?? '-'}', style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
          const SizedBox(height: 2),
          Text('跑步时间 ${appeal['startTime'] ?? '-'}', style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
          const SizedBox(height: 10),
          Divider(height: 1, color: _dividerColor),
          const SizedBox(height: 10),
          Text('申诉内容', style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
          const SizedBox(height: 4),
          Text(appeal['content'] ?? '-', style: TextStyle(fontSize: 13, height: 1.4, color: _primaryTextColor)),
          if (remark != null && remark.toString().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: _fieldColor, borderRadius: BorderRadius.circular(10)),
              child: Text('审核备注：$remark', style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
            ),
          ],
          if (status == 0) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        elevation: 0,
                        backgroundColor: _goldFill,
                        foregroundColor: const Color(0xFF111827),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _auditAppeal(appeal, 1),
                      child: const Text('通过', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
                        side: BorderSide(color: _isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFECACA)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _auditAppeal(appeal, 2),
                      child: const Text('驳回', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
