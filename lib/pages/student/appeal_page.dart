import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

class AppealPage extends StatefulWidget {
  final Map<String, dynamic> record;
  const AppealPage({super.key, required this.record});

  @override
  State<AppealPage> createState() => _AppealPageState();
}

class _AppealPageState extends State<AppealPage> {
  final _contentController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final content = _contentController.text.trim();
    if (content.isEmpty) {
      EasyLoading.showError('请输入申诉内容');
      return;
    }
    setState(() => _submitting = true);
    try {
      await ApiService.submitAppeal(widget.record['id'], content);
      EasyLoading.showSuccess('申诉已提交');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      EasyLoading.showError('提交失败: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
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

  String _formatStart(dynamic value) {
    final s = (value ?? '').toString();
    if (s.isEmpty) return '-';
    return s.length >= 16 ? s.substring(0, 16).replaceFirst('T', ' ') : s;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('发起申诉'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                _buildRecordCard(),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    '申诉说明',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _secondaryTextColor),
                  ),
                ),
                _buildInputCard(),
              ],
            ),
          ),
          _buildSubmitBar(),
        ],
      ),
    );
  }

  Widget _buildRecordCard() {
    return Container(
      padding: const EdgeInsets.all(16),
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
            child: Icon(Icons.receipt_long_outlined, size: 18, color: _brandTextColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '记录编号 ${widget.record['id']}',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
                ),
                const SizedBox(height: 2),
                Text(
                  '开始时间 ${_formatStart(widget.record['startTime'])}',
                  style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _contentController,
            maxLines: 6,
            maxLength: 300,
            style: TextStyle(fontSize: 14, height: 1.5, color: _primaryTextColor),
            decoration: InputDecoration(
              hintText: '请说明申诉原因，如：当日确实到校跑步，但定位异常导致成绩作废…',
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
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 14, color: _secondaryTextColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '提交后由体育教师人工复核，请如实描述，审核结果可在记录详情中查看。',
                  style: TextStyle(fontSize: 12, height: 1.5, color: _secondaryTextColor),
                ),
              ),
            ],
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
                : const Text('提交申诉'),
          ),
        ),
      ),
    );
  }
}
