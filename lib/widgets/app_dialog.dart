import 'package:flutter/material.dart';

/// 弹窗按钮样式：金色主操作 / 红色危险操作 / 灰色次要操作
enum AppDialogActionStyle { primary, danger, ghost }

/// 统一风格弹窗：圆角 16、右上角关闭、标题 + 状态胶囊 + 说明 + 纵向按钮。
class AppDialog extends StatelessWidget {
  final String title;
  final String? message;
  final Widget? content;
  final String? statusLabel;
  final Color? statusColor;
  final List<Widget> actions;
  final bool dismissible;

  const AppDialog({
    super.key,
    required this.title,
    this.message,
    this.content,
    this.statusLabel,
    this.statusColor,
    this.actions = const [],
    this.dismissible = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final primaryText = isDark ? Colors.white : const Color(0xFF111827);
    final secondaryText = isDark ? Colors.white60 : const Color(0xFF6B7280);
    final fieldColor = isDark ? Colors.white10 : const Color(0xFFF5F6FA);
    final badgeColor = statusColor ?? (isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A));

    return PopScope(
      canPop: dismissible,
      child: Dialog(
        backgroundColor: cardColor,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: primaryText),
                      ),
                    ),
                    InkWell(
                      onTap: () => Navigator.pop(context),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(color: fieldColor, shape: BoxShape.circle),
                        child: Icon(Icons.close, size: 16, color: secondaryText),
                      ),
                    ),
                  ],
                ),
                if (statusLabel != null) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: badgeColor.withOpacity(isDark ? 0.2 : 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        statusLabel!,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: badgeColor),
                      ),
                    ),
                  ),
                ],
                if (message != null) ...[
                  const SizedBox(height: 12),
                  Text(message!, style: TextStyle(fontSize: 14, height: 1.6, color: secondaryText)),
                ],
                if (content != null) ...[
                  const SizedBox(height: 12),
                  content!,
                ],
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  for (var i = 0; i < actions.length; i++)
                    Padding(
                      padding: EdgeInsets.only(bottom: i == actions.length - 1 ? 0 : 10),
                      child: actions[i],
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 弹窗按钮：primary 金色填充、danger 红色描边、ghost 灰色描边。
Widget appDialogButton(
  BuildContext context,
  String label, {
  VoidCallback? onTap,
  AppDialogActionStyle style = AppDialogActionStyle.ghost,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  late final Color background;
  late final Color foreground;
  Border? border;
  switch (style) {
    case AppDialogActionStyle.primary:
      background = const Color(0xFFFFD700);
      foreground = const Color(0xFF111827);
      break;
    case AppDialogActionStyle.danger:
      background = Colors.transparent;
      foreground = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
      border = Border.all(color: foreground.withOpacity(0.5));
      break;
    case AppDialogActionStyle.ghost:
      background = Colors.transparent;
      foreground = isDark ? Colors.white70 : const Color(0xFF6B7280);
      border = Border.all(color: isDark ? Colors.white24 : const Color(0xFFE5E7EB));
      break;
  }
  final radius = BorderRadius.circular(style == AppDialogActionStyle.ghost ? 12 : 14);
  return SizedBox(
    height: style == AppDialogActionStyle.ghost ? 44 : 48,
    child: Material(
      color: background,
      shape: RoundedRectangleBorder(borderRadius: radius, side: border?.top ?? BorderSide.none),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: style == AppDialogActionStyle.ghost ? 14 : 15,
              fontWeight: style == AppDialogActionStyle.ghost ? FontWeight.w500 : FontWeight.w600,
              color: foreground,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 横向按钮组：用于「取消 + 确认」两个操作，等宽排列。
Widget appDialogActionRow(List<Widget> buttons) {
  return Row(
    children: [
      for (var i = 0; i < buttons.length; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(child: buttons[i]),
      ],
    ],
  );
}
