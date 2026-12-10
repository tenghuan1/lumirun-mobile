import 'package:flutter/material.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:intl/intl.dart';
import 'package:smart_run_mobile/services/api_service.dart';

/// 免测申请（#8）：伤病或其他情况学生在线申请，体育教师审核。
class ExemptionPage extends StatefulWidget {
  const ExemptionPage({super.key});

  @override
  State<ExemptionPage> createState() => _ExemptionPageState();
}

class _ExemptionPageState extends State<ExemptionPage> {
  /// 可申请的类型：只保留伤病与其他。
  static const _reasonTypes = {
    1: '伤病',
    4: '其他',
  };

  /// 历史记录展示用完整映射：早期版本存在残疾(2)、孕产(3)，
  /// 这些记录仍需正常显示名称，不能退化成“其他”。
  static const _reasonTypeLabels = {
    1: '伤病',
    2: '残疾',
    3: '孕产',
    4: '其他',
  };

  int _reasonType = 1;
  bool _fullTerm = false;
  DateTimeRange? _range;
  final _descController = TextEditingController();
  List<Map<String, dynamic>> _myApplications = [];
  bool _loading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadApplications();
  }

  Future<void> _loadApplications() async {
    try {
      final list = await ApiService.getStudentExemptions();
      if (mounted) setState(() => _myApplications = list);
    } catch (_) {
      // 首次无记录时接口也可能报错，保持空列表
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final desc = _descController.text.trim();
    if (desc.length < 10) {
      EasyLoading.showError('请填写至少10字的情况说明');
      return;
    }
    if (!_fullTerm && _range == null) {
      EasyLoading.showError('请选择免测日期区间，或勾选本学期全免');
      return;
    }
    setState(() => _submitting = true);
    try {
      final fmt = DateFormat('yyyy-MM-dd');
      await ApiService.submitExemption({
        'reasonType': _reasonType,
        'reasonDesc': desc,
        'fullTerm': _fullTerm ? 1 : 0,
        'startDate': _fullTerm ? fmt.format(DateTime.now()) : fmt.format(_range!.start),
        'endDate': _fullTerm
            ? fmt.format(DateTime.now().add(const Duration(days: 180)))
            : fmt.format(_range!.end),
      });
      EasyLoading.showSuccess('申请已提交');
      _descController.clear();
      setState(() {
        _range = null;
        _fullTerm = false;
      });
      ApiService.track('exemption_submit', props: {'reason_type': _reasonType});
      await _loadApplications();
    } catch (e) {
      EasyLoading.showError('$e');
    } finally {
      setState(() => _submitting = false);
    }
  }

  String _statusLabel(int? status) {
    switch (status) {
      case 0: return '待审核';
      case 1: return '已通过';
      case 2: return '已驳回';
      default: return '-';
    }
  }

  Color _statusColor(int? status) {
    switch (status) {
      case 1: return _isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
      case 2: return _isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
      default: return _isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
    }
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);
  Color get _fieldColor => _isDark ? Colors.white10 : const Color(0xFFF5F6FA);
  Color get _brandTextColor => _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00);
  Color get _goldFill => const Color(0xFFFFD700);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('免测申请'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    children: [
                      _buildIntroCard(),
                      const SizedBox(height: 16),
                      _buildSectionTitle('申请信息'),
                      const SizedBox(height: 8),
                      _buildFormCard(),
                      const SizedBox(height: 20),
                      _buildSectionTitle('我的申请记录'),
                      const SizedBox(height: 8),
                      _buildApplicationsCard(),
                    ],
                  ),
                ),
                _buildSubmitBar(),
              ],
            ),
    );
  }

  Widget _buildIntroCard() {
    return Container(
      padding: const EdgeInsets.all(16),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: _goldFill.withOpacity(_isDark ? 0.16 : 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.health_and_safety_outlined, size: 19, color: _brandTextColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '因伤病或其他原因无法参加跑步锻炼的学生，可在此提交免测申请，'
              '经体育教师审核通过后，免测期内跑步计划将自动豁免。',
              style: TextStyle(fontSize: 13, height: 1.6, color: _secondaryTextColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _secondaryTextColor),
      ),
    );
  }

  Widget _buildFormCard() {
    return Container(
      padding: const EdgeInsets.all(16),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFieldLabel('免测类型'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _reasonTypes.entries.map((e) {
              return _buildReasonPill(e.key, e.value);
            }).toList(),
          ),
          const SizedBox(height: 18),
          _buildFieldLabel('情况说明'),
          const SizedBox(height: 8),
          TextField(
            controller: _descController,
            maxLines: 4,
            maxLength: 200,
            style: TextStyle(fontSize: 14, color: _primaryTextColor),
            decoration: InputDecoration(
              hintText: '请详细描述身体状况及医院诊断情况（至少10字）',
              hintStyle: TextStyle(fontSize: 13, color: _secondaryTextColor),
              filled: true,
              fillColor: _fieldColor,
              counterStyle: TextStyle(fontSize: 11, color: _secondaryTextColor),
              contentPadding: const EdgeInsets.all(12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: _goldFill, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _buildFieldLabel('免测期限'),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => setState(() {
              _fullTerm = !_fullTerm;
              if (_fullTerm) _range = null;
            }),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: _fullTerm ? _goldFill : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: _fullTerm ? _goldFill : (_isDark ? Colors.white24 : const Color(0xFFD1D5DB)),
                        width: 1.5,
                      ),
                    ),
                    child: _fullTerm
                        ? const Icon(Icons.check, size: 14, color: Color(0xFF111827))
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '本学期全免',
                      style: TextStyle(fontSize: 14, color: _primaryTextColor),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!_fullTerm) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: Icon(Icons.calendar_today_outlined, size: 16, color: _brandTextColor),
              label: Text(
                _range == null
                    ? '选择日期区间'
                    : '${DateFormat('yyyy-MM-dd').format(_range!.start)} 至 ${DateFormat('yyyy-MM-dd').format(_range!.end)}',
                style: TextStyle(fontSize: 13, color: _primaryTextColor),
              ),
              onPressed: () async {
                final now = DateTime.now();
                final picked = await showDateRangePicker(
                  context: context,
                  firstDate: now.subtract(const Duration(days: 30)),
                  lastDate: now.add(const Duration(days: 365)),
                );
                if (picked != null) setState(() => _range = picked);
              },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
                side: BorderSide(color: _isDark ? Colors.white24 : const Color(0xFFE5E7EB)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFieldLabel(String text) {
    return Text(
      text,
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: _primaryTextColor),
    );
  }

  Widget _buildReasonPill(int value, String label) {
    final selected = _reasonType == value;
    return GestureDetector(
      onTap: () => setState(() => _reasonType = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? _goldFill : _fieldColor,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? const Color(0xFF111827) : _secondaryTextColor,
          ),
        ),
      ),
    );
  }

  Widget _buildApplicationsCard() {
    if (_myApplications.isEmpty) {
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
          child: Text('暂无申请记录', style: TextStyle(fontSize: 13, color: _secondaryTextColor)),
        ),
      );
    }
    return Container(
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
          for (var i = 0; i < _myApplications.length; i++) ...[
            if (i > 0)
              Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: _dividerColor),
            _buildApplicationRow(_myApplications[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildApplicationRow(Map<String, dynamic> app) {
    final status = (app['status'] as num?)?.toInt() ?? 0;
    final color = _statusColor(status);
    final period = app['fullTerm'] == 1
        ? '本学期全免'
        : '${app['startDate']} 至 ${app['endDate']}';
    final remark = '${app['auditRemark'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _goldFill.withOpacity(_isDark ? 0.16 : 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.event_busy_outlined, size: 18, color: _brandTextColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _reasonTypeLabels[app['reasonType']] ?? '其他',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      period,
                      style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withOpacity(_isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _statusLabel(status),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            app['reasonDesc']?.toString() ?? '',
            style: TextStyle(fontSize: 13, height: 1.5, color: _primaryTextColor),
          ),
          if (remark.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '教师意见：$remark',
                style: TextStyle(fontSize: 12, color: color),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSubmitBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          height: 48,
          child: ElevatedButton(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: _goldFill,
              foregroundColor: const Color(0xFF111827),
              disabledBackgroundColor: _goldFill.withOpacity(0.5),
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            child: _submitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF111827)),
                  )
                : const Text('提交申请'),
          ),
        ),
      ),
    );
  }
}
