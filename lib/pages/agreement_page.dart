import 'package:flutter/material.dart';

class AgreementPage extends StatelessWidget {
  final String title;
  final List<String> sections;

  const AgreementPage({
    super.key,
    required this.title,
    required this.sections,
  });

  factory AgreementPage.serviceAgreement() {
    return const AgreementPage(
      title: '用户服务协议',
      sections: <String>[
        '欢迎使用逐光App（以下简称"本应用"）。本应用由逐光科技有限公司（以下简称"我们"）提供。',
        '1. 服务条款的接受\n在使用本应用前，请您仔细阅读本协议。通过使用本应用，您表示同意接受本协议的所有条款。如果您不同意本协议的任何内容，请勿使用本应用。',
        '2. 服务说明\n本应用旨在为学生提供校园跑步服务，包括但不限于跑步记录、轨迹追踪、人脸核验等功能。我们保留随时修改、暂停或终止服务的权利。',
        '3. 用户责任\n用户应妥善保管账号密码，对账号下的一切行为负责。用户不得利用本应用从事任何违法违规活动。用户应确保提供的个人信息真实、准确、完整。',
        '4. 隐私保护\n我们重视用户隐私保护，具体请参阅《隐私政策》。我们将采取合理的安全措施保护您的个人信息。',
        '5. 免责声明\n因不可抗力或系统维护等原因导致的服务中断，我们不承担法律责任。我们对因使用本应用而产生的间接损失不承担责任。',
        '6. 协议变更\n我们有权根据需要修改本协议，修改后的协议将在应用内公示。继续使用本应用即表示您接受修改后的协议。',
        '7. 联系我们\n如您对本协议有任何疑问，请联系我们：support@smartrun.cn。',
      ],
    );
  }

  factory AgreementPage.privacyPolicy() {
    return const AgreementPage(
      title: '隐私政策',
      sections: <String>[
        '本隐私政策说明了逐光App（以下简称"本应用"）如何收集、使用和保护您的个人信息。',
        '1. 信息收集\n我们收集的信息包括：\n• 注册信息：学号、姓名、班级等\n• 位置信息：跑步时的GPS轨迹数据\n• 设备信息：设备型号、操作系统版本等\n• 人脸信息：用于身份核验的人脸特征数据',
        '2. 信息使用\n我们收集的信息用于：\n• 提供跑步记录和轨迹追踪服务\n• 身份核验，防止代跑行为\n• 优化应用性能和用户体验\n• 遵守法律法规要求',
        '3. 信息存储与保护\n您的个人信息将存储在安全的服务器上。我们采取行业内通行的安全措施保护您的数据。人脸特征数据仅用于核验，不用于其他目的。',
        '4. 信息共享\n我们不会将您的个人信息出售给第三方。在以下情况下，我们可能会共享您的信息：\n• 获得您的明确同意\n• 法律法规要求\n• 保护用户或公众的合法权益',
        '5. 用户权利\n您有权查看、更正或删除您的个人信息。您可以通过应用内设置或联系我们来行使这些权利。',
        '6. 儿童隐私\n本应用面向在校学生，我们重视未成年人隐私保护。如您是未满18周岁的用户，请在监护人的指导下使用本应用。',
        '7. 政策更新\n我们可能会更新本隐私政策。更新后的政策将在应用内公示。继续使用本应用即表示您接受更新后的政策。',
        '8. 联系方式\n如您对本隐私政策有任何疑问或投诉，请联系我们：support@smartrun.cn。',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : const Color(0xFF111827);
    final secondary = isDark ? Colors.white60 : const Color(0xFF6B7280);

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 30),
        itemCount: sections.length,
        separatorBuilder: (_, __) => const SizedBox(height: 18),
        itemBuilder: (context, index) {
          final raw = sections[index];
          final lines = raw.split('\n');
          if (lines.length > 1) {
            final heading = lines.first;
            final body = lines.skip(1).join('\n');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  heading,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: primary),
                ),
                const SizedBox(height: 8),
                Text(
                  body,
                  style: TextStyle(fontSize: 13, height: 1.8, color: secondary),
                ),
              ],
            );
          }
          return Text(
            raw,
            style: TextStyle(fontSize: 13, height: 1.8, color: secondary),
          );
        },
      ),
    );
  }
}
