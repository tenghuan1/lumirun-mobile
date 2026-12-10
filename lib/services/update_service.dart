import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:smart_run_mobile/constants/api_constants.dart';
import 'package:smart_run_mobile/widgets/app_dialog.dart';

/// 应用内检查更新 → 下载 APK → 调起原生安装。
class UpdateService {
  static const MethodChannel _channel =
      MethodChannel('com.smartrun.mobile/update');

  static bool _checking = false;

  /// 检查版本并弹窗提示更新。
  /// [silent] 为 true 时（默认），无更新或任何异常均静默返回；
  /// 为 false 时，无更新提示"已是最新版本"，失败提示错误。
  static Future<void> checkAndPrompt(BuildContext context,
      {bool silent = true}) async {
    if (_checking) return;
    _checking = true;
    try {
      final info = await PackageInfo.fromPlatform();
      // Android 上 buildNumber 即 versionCode
      final currentCode = int.tryParse(info.buildNumber) ?? 0;
      final remote = await _fetchVersionInfo();
      final remoteCode = (remote['versionCode'] as num?)?.toInt() ?? 0;
      if (remoteCode <= currentCode) {
        if (!silent) EasyLoading.showInfo('已是最新版本');
        return;
      }
      if (!context.mounted) return;
      final versionName = (remote['versionName'] ?? '').toString();
      final notes = (remote['notes'] ?? '').toString();
      final force = remote['forceUpdate'] == true;
      final url = (remote['url'] ?? '').toString();
      if (url.isEmpty) {
        if (!silent) EasyLoading.showError('更新配置缺少下载地址');
        return;
      }
      final confirmed = await _showUpdateDialog(
          context, versionName, notes, force);
      if (confirmed != true || !context.mounted) return;
      await _downloadAndInstall(context, url, force);
    } catch (e) {
      if (!silent) EasyLoading.showError('检查更新失败: $e');
    } finally {
      _checking = false;
    }
  }

  static Future<Map<String, dynamic>> _fetchVersionInfo() async {
    final client = _createClient();
    try {
      final response = await client
          .get(Uri.parse('${ApiConstants.apkBaseUrl}/version.json'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map<String, dynamic>) {
        throw Exception('version.json 格式错误');
      }
      return data;
    } finally {
      client.close();
    }
  }

  static Future<bool?> _showUpdateDialog(
      BuildContext context, String versionName, String notes, bool force) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: !force,
      builder: (ctx) => AppDialog(
        title: '发现新版本${versionName.isEmpty ? '' : ' v$versionName'}',
        message: notes.isEmpty ? '有可用更新' : notes,
        dismissible: !force,
        actions: [
          if (force)
            appDialogButton(ctx, '立即下载', style: AppDialogActionStyle.primary,
                onTap: () => Navigator.pop(ctx, true))
          else
            appDialogActionRow([
              appDialogButton(ctx, '以后再说', onTap: () => Navigator.pop(ctx, false)),
              appDialogButton(ctx, '立即下载', style: AppDialogActionStyle.primary,
                  onTap: () => Navigator.pop(ctx, true)),
            ]),
        ],
      ),
    );
  }

  /// 下载到应用支持目录并调起安装，失败时允许重试。
  static Future<void> _downloadAndInstall(
      BuildContext context, String url, bool force) async {
    while (true) {
      try {
        EasyLoading.showProgress(0, status: '下载中 0.0%');
        final filePath = await _downloadApk(url);
        EasyLoading.dismiss();
        await _channel.invokeMethod<bool>('installApk', {'path': filePath});
        return;
      } catch (e) {
        EasyLoading.dismiss();
        if (!context.mounted) return;
        final retry = await showDialog<bool>(
          context: context,
          barrierDismissible: !force,
          builder: (ctx) => AppDialog(
            title: '更新失败',
            message: '下载或安装调起失败：$e',
            dismissible: !force,
            actions: [
              if (force)
                appDialogButton(ctx, '重试', style: AppDialogActionStyle.primary,
                    onTap: () => Navigator.pop(ctx, true))
              else
                appDialogActionRow([
                  appDialogButton(ctx, '取消', onTap: () => Navigator.pop(ctx, false)),
                  appDialogButton(ctx, '重试', style: AppDialogActionStyle.primary,
                      onTap: () => Navigator.pop(ctx, true)),
                ]),
            ],
          ),
        );
        if (retry != true) return;
      }
    }
  }

  static Future<String> _downloadApk(String url) async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/update.apk');
    if (file.existsSync()) {
      await file.delete();
    }
    final client = _createClient();
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await client.send(request).timeout(
            const Duration(seconds: 30),
          );
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final total = response.contentLength ?? 0;
      int received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            final ratio = received / total;
            EasyLoading.showProgress(
              ratio,
              status: '下载中 ${(ratio * 100).toStringAsFixed(1)}%',
            );
          } else {
            EasyLoading.show(
                status: '下载中 ${(received / 1024 / 1024).toStringAsFixed(1)}MB');
          }
        }
      } finally {
        await sink.close();
      }
      if (total > 0 && received < total) {
        throw Exception('下载不完整');
      }
      return file.path;
    } finally {
      client.close();
    }
  }

  /// 服务器 39.105.93.228 为自签 HTTPS 证书，此处忽略证书校验。
  /// TODO: 服务器换用正规 CA 证书后，移除 badCertificateCallback，
  /// 改用默认 http.Client（与 api_service.dart 保持一致）。
  static http.Client _createClient() {
    final httpClient = HttpClient()
      ..badCertificateCallback = (_, __, ___) => true;
    return IOClient(httpClient);
  }
}
