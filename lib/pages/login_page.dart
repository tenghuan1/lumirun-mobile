import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/services/student/app_state_service.dart';
import 'package:smart_run_mobile/utils/jwt_helper.dart';
import 'package:smart_run_mobile/pages/student/main_page.dart';
import 'package:smart_run_mobile/pages/student/face_register_page.dart';
import 'package:smart_run_mobile/pages/teacher/main_page.dart';
import 'package:smart_run_mobile/pages/agreement_page.dart';
import 'package:smart_run_mobile/widgets/app_dialog.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _accountController = TextEditingController();
  final _passwordController = TextEditingController();
  final _accountFocus = FocusNode();
  final _passwordFocus = FocusNode();

  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _agreedToTerms = false;

  @override
  void dispose() {
    _accountFocus.dispose();
    _passwordFocus.dispose();
    _accountController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _passwordFocus.addListener(_ensureKeyboardVisible);
  }

  /// 部分国产 ROM 的“安全键盘”在切入密码框时会切换输入法并收起一次键盘，
  /// 表现为第一次点击只能聚焦、无法输入（Flutter issue #68571）。
  /// 等输入法切换完成后再主动唤起一次键盘。
  void _ensureKeyboardVisible() {
    if (!_passwordFocus.hasFocus) return;
    Future.delayed(const Duration(milliseconds: 120), () {
      if (!mounted || !_passwordFocus.hasFocus) return;
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    });
  }

  /// 在 pointer down 阶段补一次聚焦，让框架在输入法切换后还能再唤起一次键盘，
  /// 避免“第一次点击密码框马上又失去焦点、要点第二次”的问题。
  Widget _tapToFocus(FocusNode node, Widget child) {
    return Listener(
      onPointerDown: (_) {
        if (!node.hasFocus) node.requestFocus();
      },
      child: child,
    );
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_agreedToTerms) {
      EasyLoading.showError('请先阅读并同意用户服务协议和隐私政策');
      return;
    }

    setState(() => _isLoading = true);
    EasyLoading.show(status: '登录中...');

    try {
      final account = _accountController.text.trim();
      final password = _passwordController.text.trim();
      String token;
      int? loginSchoolId;

      // 先尝试学生登录，失败再尝试教师登录
      var studentResp = await ApiService.studentLogin(account, password);
      if (studentResp.code == 409 && studentResp.schools.isNotEmpty) {
        // 学号在多校均密码匹配：弹出选校后带 schoolId 重试
        final picked = await _pickSchool(studentResp.schools);
        if (picked == null) {
          EasyLoading.showError(
              studentResp.msg.isNotEmpty ? studentResp.msg : '请选择学校后登录');
          return;
        }
        studentResp =
            await ApiService.studentLogin(account, password, schoolId: picked);
      }
      if (studentResp.code == 200 &&
          studentResp.data != null &&
          studentResp.data!.isNotEmpty) {
        token = studentResp.data!;
        loginSchoolId = studentResp.schoolId;
        if (studentResp.needPasswordChange) {
          EasyLoading.showInfo('当前为初始密码，请尽快在"我的-修改密码"中修改');
        }
      } else {
        var teacherResp = await ApiService.teacherLogin(account, password);
        if (teacherResp.code == 409 && teacherResp.schools.isNotEmpty) {
          final picked = await _pickSchool(teacherResp.schools);
          if (picked == null) {
            EasyLoading.showError(
                teacherResp.msg.isNotEmpty ? teacherResp.msg : '请选择学校后登录');
            return;
          }
          teacherResp = await ApiService.teacherLogin(account, password,
              schoolId: picked);
        }
        if (teacherResp.code == 200 &&
            teacherResp.token != null &&
            teacherResp.token!.isNotEmpty) {
          token = teacherResp.token!;
          loginSchoolId = teacherResp.schoolId;
          if (teacherResp.needPasswordChange) {
            EasyLoading.showInfo('当前为初始密码，请尽快在"我的-修改密码"中修改');
          }
        } else {
          EasyLoading.showError(
            teacherResp.msg.isNotEmpty ? teacherResp.msg : '登录失败',
          );
          return;
        }
      }

      final decodedRole = JwtHelper.getRole(token);
      if (decodedRole == null) {
        EasyLoading.showError('登录凭证解析失败，请重试');
        return;
      }

      await ApiService.saveToken(token);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('role', decodedRole);
      // 保存归属学校，跑步配置/围栏接口按本校 schoolId 请求（多租户）
      if (loginSchoolId != null && loginSchoolId > 0) {
        await AppStateService.setSchoolId(loginSchoolId);
      }

      if (decodedRole == 'student') {
        final student = await ApiService.getStudentInfo();
        if (!mounted) return;
        // 调试模式下跳过人脸注册页，便于模拟器无相机环境直接测试跑步流程
        // release 构建时 kDebugMode 为 false，不会跳过人脸注册
        const skipFaceRegister = kDebugMode;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => student.faceStatus == 0 && !skipFaceRegister
                ? const FaceRegisterPage()
                : const StudentMainPage(),
          ),
        );
      } else if (decodedRole == 'teacher' || decodedRole == 'admin') {
        await ApiService.getTeacherInfo();
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const TeacherMainPage()),
        );
      } else {
        EasyLoading.showError('未知账号类型: $decodedRole');
      }
    } catch (e) {
      EasyLoading.showError('登录失败: $e');
    } finally {
      setState(() => _isLoading = false);
      EasyLoading.dismiss();
    }
  }

  /// 多校同学号且密码均匹配时（后端 409），弹出候选学校选择框。
  /// 返回选中的 schoolId；用户点蒙层取消时返回 null。
  Future<int?> _pickSchool(List<Map<String, dynamic>> schools) async {
    EasyLoading.dismiss();
    if (!mounted) return null;
    final id = await showDialog<int>(
      context: context,
      builder: (ctx) => AppDialog(
        title: '选择学校',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: schools.map((s) {
            final name = s['schoolName']?.toString() ?? '学校${s['schoolId']}';
            return ListTile(
              leading: const Icon(Icons.school_outlined),
              title: Text(name),
              onTap: () => Navigator.pop(ctx, (s['schoolId'] as num?)?.toInt()),
            );
          }).toList(),
        ),
      ),
    );
    if (id != null && mounted) {
      EasyLoading.show(status: '登录中...');
    }
    return id;
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);
  Color get _fieldColor => _isDark ? Colors.white10 : const Color(0xFFF5F6FA);
  Color get _brandTextColor => _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00);
  Color get _goldFill => const Color(0xFFFFD700);

  InputDecoration _buildInputDecoration({
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 14, color: _secondaryTextColor),
      prefixIcon: Icon(icon, size: 20, color: _secondaryTextColor),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: _fieldColor,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: _goldFill,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: _goldFill.withOpacity(_isDark ? 0.28 : 0.32),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.directions_run_rounded, size: 36, color: Color(0xFF111827)),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  '逐光',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: _primaryTextColor),
                ),
                const SizedBox(height: 6),
                Text(
                  '防代跑 · 真实记录每一次奔跑',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: _secondaryTextColor),
                ),
                const SizedBox(height: 32),
                Container(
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
                    children: [
                      _tapToFocus(
                        _accountFocus,
                        TextFormField(
                          controller: _accountController,
                          focusNode: _accountFocus,
                          textInputAction: TextInputAction.next,
                          scrollPadding: const EdgeInsets.only(bottom: 160),
                          onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                          style: TextStyle(fontSize: 14, color: _primaryTextColor),
                          decoration: _buildInputDecoration(
                            hint: '学号 / 教师工号',
                            icon: Icons.person_outline_rounded,
                          ),
                          validator: (value) =>
                              value?.isEmpty ?? true ? '请输入账号' : null,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _tapToFocus(
                        _passwordFocus,
                        TextFormField(
                          controller: _passwordController,
                          focusNode: _passwordFocus,
                          obscureText: _obscurePassword,
                          enableSuggestions: false,
                          autocorrect: false,
                          textInputAction: TextInputAction.done,
                          scrollPadding: const EdgeInsets.only(bottom: 160),
                          onFieldSubmitted: (_) => _login(),
                          style: TextStyle(fontSize: 14, color: _primaryTextColor),
                          decoration: _buildInputDecoration(
                            hint: '密码',
                            icon: Icons.lock_outline_rounded,
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                                size: 20,
                                color: _secondaryTextColor,
                              ),
                              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                            ),
                          ),
                          validator: (value) =>
                              value?.isEmpty ?? true ? '请输入密码' : null,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _isLoading ? null : _showForgotPasswordDialog,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            '忘记密码？',
                            style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _isLoading ? null : _login,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _goldFill,
                            foregroundColor: const Color(0xFF111827),
                            disabledBackgroundColor: _goldFill.withOpacity(0.5),
                            elevation: 0,
                            minimumSize: const Size(double.infinity, 48),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                          child: _isLoading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF111827)),
                                )
                              : const Text('登录'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _buildAgreementRow(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAgreementRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () => setState(() => _agreedToTerms = !_agreedToTerms),
          child: Container(
            width: 18,
            height: 18,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(
              color: _agreedToTerms ? _goldFill : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: _agreedToTerms
                    ? _goldFill
                    : (_isDark ? Colors.white30 : const Color(0xFFD1D5DB)),
                width: 1.5,
              ),
            ),
            child: _agreedToTerms
                ? const Icon(Icons.check, size: 13, color: Color(0xFF111827))
                : null,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              GestureDetector(
                onTap: () => setState(() => _agreedToTerms = !_agreedToTerms),
                child: Text(
                  '已阅读并同意',
                  style: TextStyle(fontSize: 12, color: _secondaryTextColor),
                ),
              ),
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => AgreementPage.serviceAgreement()),
                ),
                child: Text(
                  '《用户服务协议》',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _brandTextColor),
                ),
              ),
              Text('和', style: TextStyle(fontSize: 12, color: _secondaryTextColor)),
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => AgreementPage.privacyPolicy()),
                ),
                child: Text(
                  '《隐私政策》',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _brandTextColor),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 忘记密码：凭学号 + 姓名 + 班级验证身份后重置为初始密码。
  Future<void> _showForgotPasswordDialog() async {
    final input = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _ForgotPasswordDialog(),
    );
    if (!mounted || input == null) return;
    final no = input['studentNo'] ?? '';
    final nm = input['name'] ?? '';
    final cls = input['className'] ?? '';
    if (no.isEmpty || nm.isEmpty || cls.isEmpty) return;
    await _doResetPassword(no, nm, cls);
  }

  Future<void> _doResetPassword(String studentNo, String name, String className,
      {int? schoolId}) async {
    EasyLoading.show(status: '验证中...');
    try {
      final result = await ApiService.resetStudentPassword(
        studentNo: studentNo,
        name: name,
        className: className,
        schoolId: schoolId,
      );
      EasyLoading.dismiss();
      final code = result['code'];
      if (code == 200) {
        _accountController.text = studentNo;
        _passwordController.clear();
        EasyLoading.showSuccess(result['msg']?.toString() ?? '密码已重置为 123456');
        return;
      }
      if (code == 409) {
        final schools =
            ((result['data'] as Map?)?['schools'] as List?) ?? const [];
        if (schools.isEmpty || !mounted) {
          EasyLoading.showError('该学号在多所学校匹配，请选择学校');
          return;
        }
        final picked = await _pickSchoolForReset(schools);
        if (picked != null) {
          await _doResetPassword(studentNo, name, className, schoolId: picked);
        }
        return;
      }
      EasyLoading.showError(result['msg']?.toString() ?? '重置失败');
    } catch (e) {
      EasyLoading.dismiss();
      EasyLoading.showError('重置失败: $e');
    }
  }

  /// 多校场景下让用户选择学校，返回学校 ID。
  Future<int?> _pickSchoolForReset(List schools) async {
    return showDialog<int>(
      context: context,
      builder: (ctx) => AppDialog(
        title: '请选择学校',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: schools.map((s) {
            final m = s as Map;
            final id = (m['schoolId'] as num?)?.toInt();
            return ListTile(
              title: Text('${m['schoolName'] ?? '学校$id'}'),
              onTap: () => Navigator.pop(ctx, id),
            );
          }).toList(),
        ),
      ),
    );
  }
}

/// 找回密码弹窗：由自身管理输入控制器生命周期。
///
/// 之前把控制器建在外部方法里、弹窗关闭后立即 dispose，弹窗退出动画期间仍会
/// 重建 TextField，从而触发框架断言（红屏）。改用独立 StatefulWidget 后，
/// 控制器随弹窗元素一起释放，取消/返回等任何关闭方式都安全。
class _ForgotPasswordDialog extends StatefulWidget {
  const _ForgotPasswordDialog();

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _noCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _classCtrl = TextEditingController();

  @override
  void dispose() {
    _noCtrl.dispose();
    _nameCtrl.dispose();
    _classCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop({
      'studentNo': _noCtrl.text.trim(),
      'name': _nameCtrl.text.trim(),
      'className': _classCtrl.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: '找回密码',
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('验证身份后密码将重置为初始密码 123456，登录后请立即修改。',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 12),
            TextFormField(
              controller: _noCtrl,
              decoration: const InputDecoration(labelText: '学号', isDense: true),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请输入学号' : null,
            ),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: '姓名', isDense: true),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请输入姓名' : null,
            ),
            TextFormField(
              controller: _classCtrl,
              decoration: const InputDecoration(
                  labelText: '班级', hintText: '如：计算机2201', isDense: true),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请输入班级' : null,
            ),
          ],
        ),
      ),
      actions: [
        appDialogActionRow([
          appDialogButton(
            context,
            '取消',
            style: AppDialogActionStyle.ghost,
            onTap: () => Navigator.of(context).pop(),
          ),
          appDialogButton(
            context,
            '重置密码',
            style: AppDialogActionStyle.primary,
            onTap: _submit,
          ),
        ]),
      ],
    );
  }
}
