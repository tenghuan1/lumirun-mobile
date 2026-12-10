import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/models/student/user.dart';
import 'package:smart_run_mobile/pages/student/face_register_page.dart';
import 'package:smart_run_mobile/pages/student/privacy_policy_page.dart';
import 'package:smart_run_mobile/pages/student/exemption_page.dart';
import 'package:smart_run_mobile/pages/student/incentive_page.dart';
import 'package:smart_run_mobile/pages/login_page.dart';
import 'package:smart_run_mobile/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:smart_run_mobile/services/student/tile_cache_service.dart';
import 'package:smart_run_mobile/services/update_service.dart';
import 'package:smart_run_mobile/widgets/app_dialog.dart';

class ProfilePage extends StatefulWidget {
  /// 作为底部导航 tab 内嵌时隐藏 AppBar 并预留悬浮导航条的空间
  final bool embedded;
  const ProfilePage({super.key, this.embedded = false});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  StudentInfo? _studentInfo;
  bool _notificationsEnabled = true;
  bool _voiceEnabled = true;
  int _mapCacheBytes = 0;
  String _themeMode = 'system';
  bool _loading = true;

  static const String _keyNotifications = 'notifications_enabled';
  static const String _keyTheme = 'theme_mode';
  static const String _keyVoice = 'run_voice_enabled';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final info = await ApiService.getStudentInfo();
      final prefs = await SharedPreferences.getInstance();
      bool notifications = prefs.getBool(_keyNotifications) ?? true;
      bool voice = prefs.getBool(_keyVoice) ?? true;
      String theme = prefs.getString(_keyTheme) ?? 'system';
      int cacheBytes = 0;
      try {
        cacheBytes = await TileCacheService().getCacheSizeBytes();
      } catch (_) {}

      try {
        final remoteNotifications = await ApiService.getSetting(_keyNotifications);
        if (remoteNotifications.isNotEmpty) {
          notifications = remoteNotifications == 'true';
          await prefs.setBool(_keyNotifications, notifications);
        }
      } catch (_) {}

      try {
        final remoteTheme = await ApiService.getSetting(_keyTheme);
        if (remoteTheme.isNotEmpty) {
          theme = remoteTheme;
          await prefs.setString(_keyTheme, theme);
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _studentInfo = info;
        _notificationsEnabled = notifications;
        _voiceEnabled = voice;
        _mapCacheBytes = cacheBytes;
        _themeMode = theme;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      EasyLoading.showError('获取信息失败');
    }
  }

  Future<void> _saveSetting(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    if (key == _keyNotifications) {
      await prefs.setBool(key, value == 'true');
    } else {
      await prefs.setString(key, value);
    }
    try {
      await ApiService.saveSetting(key, value);
    } catch (e) {
      EasyLoading.showError('同步到服务端失败: $e');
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

  void _showFaceInfo() {
    final faceStatus = _studentInfo?.faceStatus ?? 0;
    final verified = faceStatus == 1;
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: '人脸信息',
        statusLabel: verified ? '已录入人脸' : '未录入人脸',
        statusColor: verified
            ? (_isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A))
            : (_isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706)),
        actions: verified
            ? [
                appDialogButton(
                  ctx,
                  '重新录入',
                  style: AppDialogActionStyle.primary,
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const FaceRegisterPage()));
                  },
                ),
                appDialogButton(
                  ctx,
                  '撤回授权',
                  style: AppDialogActionStyle.danger,
                  onTap: () {
                    Navigator.pop(ctx);
                    _confirmRevokeFaceConsent();
                  },
                ),
                appDialogButton(ctx, '关闭', onTap: () => Navigator.pop(ctx)),
              ]
            : const [],
      ),
    );
  }

  /// 合规要求：用户可随时撤回人脸采集同意，撤回后服务端删除全部人脸数据。
  Future<void> _confirmRevokeFaceConsent() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: '撤回人脸采集授权',
        message: '撤回后，您的人脸图片和特征数据将立即删除，跑步时不再进行人脸核验。\n'
            '未核验的成绩如被系统标记异常，可通过申诉由教师人工复核。确定撤回吗？',
        actions: [
          appDialogActionRow([
            appDialogButton(
              ctx,
              '取消',
              style: AppDialogActionStyle.ghost,
              onTap: () => Navigator.pop(ctx, false),
            ),
            appDialogButton(
              ctx,
              '撤回并删除',
              style: AppDialogActionStyle.danger,
              onTap: () => Navigator.pop(ctx, true),
            ),
          ]),
        ],
      ),
    );
    if (confirmed != true) return;
    EasyLoading.show(status: '处理中...');
    try {
      await ApiService.setFaceConsent(false);
      EasyLoading.showSuccess('已撤回授权，人脸数据已删除');
      final info = await ApiService.getStudentInfo();
      if (mounted) setState(() => _studentInfo = info);
    } catch (e) {
      EasyLoading.showError('撤回失败: $e');
    } finally {
      EasyLoading.dismiss();
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: '注销账号',
        message: '注销后将删除您的账号及人脸数据，跑步记录将保留用于学校防代跑审计。'
            '此操作不可恢复，确定注销吗？',
        actions: [
          appDialogActionRow([
            appDialogButton(
              ctx,
              '取消',
              style: AppDialogActionStyle.ghost,
              onTap: () => Navigator.pop(ctx, false),
            ),
            appDialogButton(
              ctx,
              '确认注销',
              style: AppDialogActionStyle.danger,
              onTap: () => Navigator.pop(ctx, true),
            ),
          ]),
        ],
      ),
    );
    if (confirmed != true) return;
    EasyLoading.show(status: '注销中...');
    try {
      await ApiService.deleteStudentAccount();
      EasyLoading.showSuccess('账号已注销');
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
    } catch (e) {
      EasyLoading.showError('注销失败: $e');
    } finally {
      EasyLoading.dismiss();
    }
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
            appDialogButton(
              ctx,
              '取消',
              style: AppDialogActionStyle.ghost,
              onTap: () => Navigator.pop(ctx),
            ),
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

  void _showThemePicker() {
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: '主题设置',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioListTile(
              title: const Text('跟随系统'),
              value: 'system',
              groupValue: _themeMode,
              onChanged: (value) => _setTheme(value as String, ctx),
            ),
            RadioListTile(
              title: const Text('浅色模式'),
              value: 'light',
              groupValue: _themeMode,
              onChanged: (value) => _setTheme(value as String, ctx),
            ),
            RadioListTile(
              title: const Text('深色模式'),
              value: 'dark',
              groupValue: _themeMode,
              onChanged: (value) => _setTheme(value as String, ctx),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setTheme(String mode, BuildContext ctx) async {
    Navigator.pop(ctx);
    setState(() => _themeMode = mode);
    await _saveSetting(_keyTheme, mode);
    ThemeMode themeMode;
    switch (mode) {
      case 'light': themeMode = ThemeMode.light; break;
      case 'dark': themeMode = ThemeMode.dark; break;
      default: themeMode = ThemeMode.system; break;
    }
    themeNotifier.value = themeMode;
    EasyLoading.showSuccess('主题已保存');
  }

  void _showFeedback() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: '帮助与反馈',
        content: TextField(
          controller: controller,
          maxLines: 5,
          decoration: const InputDecoration(hintText: '请输入您遇到的问题或建议', border: OutlineInputBorder()),
        ),
        actions: [
          appDialogActionRow([
            appDialogButton(
              ctx,
              '取消',
              style: AppDialogActionStyle.ghost,
              onTap: () => Navigator.pop(ctx),
            ),
            appDialogButton(
              ctx,
              '提交',
              style: AppDialogActionStyle.primary,
              onTap: () async {
                if (controller.text.trim().isEmpty) {
                  EasyLoading.showError('请输入反馈内容');
                  return;
                }
                Navigator.pop(ctx);
                EasyLoading.show(status: '提交中...');
                try {
                  await ApiService.submitFeedback(controller.text.trim());
                  EasyLoading.showSuccess('提交成功');
                } catch (e) {
                  EasyLoading.showError('提交失败: $e');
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

  Future<void> _showAbout() async {
    var version = '未知';
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version} (${info.buildNumber})';
    } catch (_) {}
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: '关于我们',
        message: '逐光防代跑系统\n版本: $version',
        actions: [
          appDialogButton(
            ctx,
            '确定',
            style: AppDialogActionStyle.primary,
            onTap: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _dividerColor => _isDark ? Colors.white12 : const Color(0xFFF0F1F4);
  Color get _brandTextColor => _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00);

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('我的'),
              backgroundColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
            ),
      body: SafeArea(
        top: widget.embedded,
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, widget.embedded ? 8 : 4, 16, widget.embedded ? 110 : 24),
          children: [
            if (widget.embedded)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 14),
                child: Text(
                  '我的',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: _primaryTextColor),
                ),
              ),
            _buildProfileCard(),
            const SizedBox(height: 20),
            _buildGroup('账号与安全', [
              _buildRowItem(
                Icons.face_outlined,
                '人脸信息',
                _showFaceInfo,
                value: (_studentInfo?.faceStatus ?? 0) == 1 ? '已录入' : '未录入',
              ),
              _buildRowItem(Icons.lock_outline_rounded, '修改密码', _showChangePassword),
            ]),
            const SizedBox(height: 20),
            _buildGroup('跑步设置', [
              _buildSwitchItem(Icons.notifications_none_rounded, '消息通知', _notificationsEnabled, (value) async {
                setState(() => _notificationsEnabled = value);
                await _saveSetting(_keyNotifications, value.toString());
              }),
              _buildSwitchItem(Icons.volume_up_outlined, '跑步语音播报', _voiceEnabled, (value) async {
                setState(() => _voiceEnabled = value);
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool(_keyVoice, value);
              }),
              _buildRowItem(Icons.cleaning_services_outlined, '地图缓存', _confirmClearMapCache, value: _cacheLabel()),
              _buildRowItem(Icons.color_lens_outlined, '主题设置', _showThemePicker, value: _themeLabel(_themeMode)),
            ]),
            const SizedBox(height: 20),
            _buildGroup('我的服务', [
              _buildRowItem(Icons.event_busy_outlined, '免测申请', () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const ExemptionPage()));
              }),
              _buildRowItem(Icons.emoji_events_outlined, '我的成就', () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const IncentivePage()));
              }),
            ]),
            const SizedBox(height: 20),
            _buildGroup('关于', [
              _buildRowItem(Icons.help_outline_rounded, '帮助与反馈', _showFeedback),
              _buildRowItem(Icons.privacy_tip_outlined, '隐私政策', () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const PrivacyPolicyPage()));
              }),
              _buildRowItem(Icons.info_outline_rounded, '关于我们', _showAbout),
              _buildRowItem(
                Icons.system_update_alt_rounded,
                '检查更新',
                () => UpdateService.checkAndPrompt(context, silent: false),
              ),
            ]),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: _logout,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFDC2626),
                side: BorderSide(color: const Color(0xFFDC2626).withOpacity(_isDark ? 0.5 : 0.35)),
                minimumSize: const Size(double.infinity, 46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('退出登录', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: _confirmDeleteAccount,
                child: Text('注销账号', style: TextStyle(color: _secondaryTextColor, fontSize: 12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileCard() {
    final info = _studentInfo;
    final name = info?.name ?? '同学';
    final faceVerified = (info?.faceStatus ?? 0) == 1;
    final sub = [info?.studentNo, info?.className]
        .where((e) => e != null && e.isNotEmpty)
        .join(' · ');
    final initial = name.isEmpty ? '同' : name.substring(0, 1);
    final faceColor = faceVerified
        ? (_isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A))
        : _secondaryTextColor;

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
        children: [
          Container(
            width: 50,
            height: 50,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Color(0xFFFFD700), shape: BoxShape.circle),
            child: Text(
              initial,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF111827)),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: _primaryTextColor)),
                const SizedBox(height: 4),
                Text(
                  sub.isEmpty ? '智慧校园' : sub,
                  style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: faceColor.withOpacity(_isDark ? 0.18 : 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              faceVerified ? '人脸已核验' : '未录入人脸',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: faceColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroup(String title, List<Widget> children) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(Divider(height: 1, thickness: 1, indent: 56, color: _dividerColor));
      }
      rows.add(children[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            title,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _secondaryTextColor),
          ),
        ),
        Container(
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
          child: Column(children: rows),
        ),
      ],
    );
  }

  Widget _buildIconBadge(IconData icon) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: const Color(0xFFFFD700).withOpacity(_isDark ? 0.16 : 0.14),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 17, color: _brandTextColor),
    );
  }

  Widget _buildRowItem(IconData icon, String title, VoidCallback onTap, {String? value}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            _buildIconBadge(icon),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title, style: TextStyle(fontSize: 14, color: _primaryTextColor)),
            ),
            if (value != null)
              Text(value, style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: _secondaryTextColor.withOpacity(0.6)),
          ],
        ),
      ),
    );
  }

  Widget _buildSwitchItem(IconData icon, String title, bool value, ValueChanged<bool> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Row(
        children: [
          _buildIconBadge(icon),
          const SizedBox(width: 12),
          Expanded(
            child: Text(title, style: TextStyle(fontSize: 14, color: _primaryTextColor)),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  String _themeLabel(String mode) {
    switch (mode) {
      case 'light': return '浅色模式';
      case 'dark': return '深色模式';
      default: return '跟随系统';
    }
  }

  String _cacheLabel() {
    if (_mapCacheBytes <= 0) return '暂无缓存';
    return '已占用 ${(_mapCacheBytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  /// 地图瓦片缓存占用可增长到 200MB，提供手动清理入口释放空间。
  Future<void> _confirmClearMapCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: '清理地图缓存',
        message: '当前占用 ${_cacheLabel()}。清理后地图将重新下载，弱网环境下首次加载会变慢，确定清理吗？',
        actions: [
          appDialogActionRow([
            appDialogButton(
              ctx,
              '取消',
              style: AppDialogActionStyle.ghost,
              onTap: () => Navigator.pop(ctx, false),
            ),
            appDialogButton(
              ctx,
              '清理',
              style: AppDialogActionStyle.primary,
              onTap: () => Navigator.pop(ctx, true),
            ),
          ]),
        ],
      ),
    );
    if (confirmed != true) return;
    EasyLoading.show(status: '清理中...');
    try {
      await TileCacheService().clearCache();
      final size = await TileCacheService().getCacheSizeBytes();
      if (mounted) setState(() => _mapCacheBytes = size);
      EasyLoading.showSuccess('缓存已清理');
    } catch (e) {
      EasyLoading.showError('清理失败: $e');
    }
  }
}
