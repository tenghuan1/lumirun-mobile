import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/pages/login_page.dart';
import 'package:smart_run_mobile/widgets/app_dialog.dart';
import 'package:smart_run_mobile/services/update_service.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TeacherProfilePage extends StatefulWidget {
  /// 作为底部导航 tab 内嵌时隐藏 AppBar 并预留悬浮导航条的空间
  final bool embedded;
  const TeacherProfilePage({super.key, this.embedded = false});

  @override
  State<TeacherProfilePage> createState() => _TeacherProfilePageState();
}

class _TeacherProfilePageState extends State<TeacherProfilePage> {
  Map<String, dynamic> _teacherInfo = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    try {
      final info = await ApiService.getTeacherInfo();
      setState(() {
        _teacherInfo = {'name': info.name, 'teacherNo': info.teacherNo, 'role': info.role};
        _loading = false;
      });
    } catch (e) {
      EasyLoading.showError('获取信息失败: $e');
      setState(() => _loading = false);
    }
  }

  Future<void> _logout() async {
    await ApiService.clearStoredToken();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('role');
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    }
  }

  String get _roleText {
    final role = _teacherInfo['role'];
    if (role == 1) return '管理员';
    return '教师';
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);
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
    final content = _loading
        ? const Center(child: CircularProgressIndicator())
        : SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, widget.embedded ? 16 : 4, 16, widget.embedded ? 120 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildProfileCard(),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    '账号与安全',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _secondaryTextColor),
                  ),
                ),
                _buildMenuCard(),
                const SizedBox(height: 24),
                _buildLogoutButton(),
              ],
            ),
          );

    if (widget.embedded) {
      return Scaffold(body: SafeArea(child: content));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('个人中心'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: content,
    );
  }

  Widget _buildProfileCard() {
    final name = (_teacherInfo['name'] ?? '教师').toString();
    final initial = name.isEmpty ? '师' : name.substring(0, 1);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration,
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Color(0xFFFFD700), shape: BoxShape.circle),
            child: Text(
              initial,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF111827)),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _primaryTextColor),
                ),
                const SizedBox(height: 4),
                Text(
                  '工号 ${_teacherInfo['teacherNo'] ?? '-'}',
                  style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _goldFill.withOpacity(_isDark ? 0.2 : 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _roleText,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _brandTextColor),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuCard() {
    return Container(
      decoration: _cardDecoration,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            _buildMenuItem(Icons.lock_outline_rounded, '修改密码', () => _showChangePassword()),
            Divider(height: 1, indent: 64, color: _dividerColor),
            _buildMenuItem(Icons.info_outline_rounded, '关于系统', () => _showAbout()),
            Divider(height: 1, indent: 64, color: _dividerColor),
            _buildMenuItem(
              Icons.system_update_alt_rounded,
              '检查更新',
              () => UpdateService.checkAndPrompt(context, silent: false),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuItem(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: _goldFill.withOpacity(_isDark ? 0.16 : 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: _brandTextColor, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _primaryTextColor),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: _secondaryTextColor),
          ],
        ),
      ),
    );
  }

  Widget _buildLogoutButton() {
    final red = _isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: red,
          side: BorderSide(color: _isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFECACA)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: _logout,
        child: const Text('退出登录', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      ),
    );
  }

  void _showChangePassword() {
    final oldController = TextEditingController();
    final newController = TextEditingController();
    final confirmController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: '修改密码',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: oldController, obscureText: true, decoration: const InputDecoration(labelText: '原密码')),
            TextField(controller: newController, obscureText: true, decoration: const InputDecoration(labelText: '新密码')),
            TextField(controller: confirmController, obscureText: true, decoration: const InputDecoration(labelText: '确认新密码')),
          ],
        ),
        actions: [
          appDialogActionRow([
            appDialogButton(ctx, '取消', onTap: () => Navigator.pop(ctx)),
            appDialogButton(
              ctx,
              '确认',
              style: AppDialogActionStyle.primary,
              onTap: () async {
                if (newController.text != confirmController.text) {
                  EasyLoading.showError('两次输入的新密码不一致');
                  return;
                }
                if (newController.text.length < 6) {
                  EasyLoading.showError('新密码至少6位');
                  return;
                }
                Navigator.pop(ctx);
                EasyLoading.show(status: '保存中...');
                try {
                  await ApiService.changePassword(oldController.text, newController.text);
                  EasyLoading.showSuccess('密码修改成功');
                } catch (e) {
                  EasyLoading.showError('密码修改失败: $e');
                } finally {
                  EasyLoading.dismiss();
                }
              },
            ),
          ]),
        ],
      ),
    );
  }

  void _showAbout() {
    showDialog(
      context: context,
      builder: (ctx) => const AppDialog(
        title: '关于系统',
        message: '逐光防代跑系统教师端\n\n基于 Flutter + OpenStreetMap + MediaPipe 构建',
      ),
    );
  }
}
