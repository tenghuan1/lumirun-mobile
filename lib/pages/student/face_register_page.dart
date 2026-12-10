import 'dart:io';
import 'package:flutter/material.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/widgets/face_camera_widget.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:smart_run_mobile/pages/student/main_page.dart';
import 'package:smart_run_mobile/widgets/app_dialog.dart';

class FaceRegisterPage extends StatefulWidget {
  const FaceRegisterPage({super.key});

  @override
  State<FaceRegisterPage> createState() => _FaceRegisterPageState();
}

class _FaceRegisterPageState extends State<FaceRegisterPage> {
  bool _isUploading = false;
  bool _consented = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showFaceConsentDialog());
  }

  /// 人脸属于敏感个人信息，采集前需单独明示同意。
  Future<void> _showFaceConsentDialog() async {
    if (!mounted) return;
    final agreed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AppDialog(
        title: '人脸信息采集授权',
        dismissible: false,
        message: '根据《个人信息保护法》及相关法律法规，人脸信息属于敏感个人信息。\n\n'
            '本次录入的人脸特征仅用于跑步身份核验（防止代跑），我们将加密存储并严格保护，'
            '不会用于其他用途，也不会向第三方提供。\n\n'
            '您可以在“我的-人脸信息”中随时删除已录入的人脸数据。',
        actions: [
          appDialogActionRow([
            appDialogButton(
              ctx,
              '不同意',
              style: AppDialogActionStyle.ghost,
              onTap: () => Navigator.pop(ctx, false),
            ),
            appDialogButton(
              ctx,
              '同意并继续',
              style: AppDialogActionStyle.primary,
              onTap: () => Navigator.pop(ctx, true),
            ),
          ]),
        ],
      ),
    );
    if (agreed == true) {
      if (mounted) setState(() => _consented = true);
      // 同意状态需上报服务端持久化，后端注册接口会校验
      try {
        await ApiService.setFaceConsent(true);
      } catch (_) {
        // 上报失败不阻塞本次录入，下次进入页面会重试
      }
    } else {
      if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _handleCaptured(File file) async {
    if (_isUploading) return;
    setState(() => _isUploading = true);

    // 端侧已在 FaceCameraWidget 完成活体检测，人脸特征由后端从图片中提取
    EasyLoading.show(status: '人脸录入中...');
    try {
      await ApiService.uploadFace(file);
      EasyLoading.showSuccess('人脸录入成功');
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const StudentMainPage()),
        );
      }
    } catch (e) {
      EasyLoading.showError('人脸录入失败: $e');
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
      }
      EasyLoading.dismiss();
    }
  }

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _cardColor => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get _primaryTextColor => _isDark ? Colors.white : const Color(0xFF111827);
  Color get _secondaryTextColor => _isDark ? Colors.white60 : const Color(0xFF6B7280);

  @override
  Widget build(BuildContext context) {
    // 未获单独同意前不启动相机
    if (!_consented) {
      return const Scaffold(backgroundColor: Colors.black);
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Column(
              children: [
                Expanded(
                  child: FaceCameraWidget(
                    title: '请将面部置于椭圆框内',
                    onCaptured: _handleCaptured,
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  decoration: BoxDecoration(
                    color: _cardColor,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFD700).withOpacity(_isDark ? 0.16 : 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.face_retouching_natural,
                                size: 19,
                                color: _isDark ? const Color(0xFFFFD700) : const Color(0xFF8A6A00),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '人脸信息仅用于跑步身份核验',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: _primaryTextColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '请保持光线充足、正对镜头，避免佩戴口罩或帽子。录入后如需要删除，可前往「我的 - 人脸信息」撤回授权。',
                          style: TextStyle(fontSize: 12, height: 1.6, color: _secondaryTextColor),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.4),
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ),
            if (_isUploading)
              Container(
                color: Colors.black.withOpacity(0.5),
                child: const Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    );
  }
}
