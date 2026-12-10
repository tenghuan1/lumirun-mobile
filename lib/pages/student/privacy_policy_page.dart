import 'package:flutter/material.dart';

/// 隐私政策（合规：《个人信息保护法》要求公开收集使用规则）。
class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  bool _isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;
  Color _primaryTextColor(BuildContext context) =>
      _isDark(context) ? Colors.white : const Color(0xFF111827);
  Color _secondaryTextColor(BuildContext context) =>
      _isDark(context) ? Colors.white60 : const Color(0xFF6B7280);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('隐私政策'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '逐光隐私政策',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: _primaryTextColor(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '更新日期：2026年9月',
              style: TextStyle(fontSize: 12, color: _secondaryTextColor(context)),
            ),
            const SizedBox(height: 20),
            const _Section(
              title: '一、我们收集哪些信息',
              content: '1. 账号信息：学号/工号、姓名、学院、班级、年级、性别，由学校统一提供，用于跑步成绩归属与统计。\n'
                  '2. 人脸信息：仅在您单独授权后采集，用于跑步身份核验（防止代跑）。人脸图片经加密后存储，人脸特征向量采用AES-GCM加密保存。\n'
                  '3. 位置信息：仅在跑步期间采集GPS轨迹，用于计算里程、验证是否在校园范围内。App不在后台时不会持续采集位置。\n'
                  '4. 设备与日志信息：设备型号、系统版本、崩溃日志，用于故障排查与服务质量改进。',
            ),
            const _Section(
              title: '二、信息如何使用',
              content: '人脸特征仅用于与您本人注册时录入的特征进行1:1比对核验，不用于身份识别以外的任何目的，不与第三方共享，不用于自动化决策或用户画像。',
            ),
            const _Section(
              title: '三、您的权利',
              content: '1. 撤回人脸授权：在“我的-人脸信息”中可随时撤回，撤回后我们将立即删除您的人脸图片与特征向量。\n'
                  '2. 删除人脸数据：可随时删除已录入的人脸。\n'
                  '3. 注销账号：注销后账号与人脸数据将被删除；跑步记录将匿名保留用于学校审计。\n'
                  '4. 查询与更正：可通过学校体育部门查询、更正您的个人信息。',
            ),
            const _Section(
              title: '四、信息存储与保护',
              content: '所有数据存储于学校指定的境内服务器。人脸特征加密存储，传输全程使用HTTPS。访问人脸数据需通过权限校验并留有审计日志。数据保留期限：人脸数据在您撤回授权或注销后立即删除；跑步记录按学校教学管理要求保留。',
            ),
            const _Section(
              title: '五、免人脸核验的替代方式',
              content: '如您不同意人脸采集，可选择不录入人脸。此时跑步仍需正常进行，但学校可能采取教师现场抽查等替代核验方式；因未核验导致的成绩异常可通过“跑步记录-申诉”提交人工复核。',
            ),
            const _Section(
              title: '六、联系我们',
              content: '对本隐私政策有任何疑问，请联系学校体育教学部门或在“我的-帮助与反馈”中提交意见。',
              isLast: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String content;
  final bool isLast;

  const _Section({required this.title, required this.content, this.isLast = false});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : const Color(0xFF111827);
    final secondary = isDark ? Colors.white60 : const Color(0xFF6B7280);
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: primary),
          ),
          const SizedBox(height: 8),
          Text(
            content,
            style: TextStyle(fontSize: 13, height: 1.7, color: secondary),
          ),
        ],
      ),
    );
  }
}
