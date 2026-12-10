import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:smart_run_mobile/pages/login_page.dart';
import 'package:smart_run_mobile/pages/student/main_page.dart';
import 'package:smart_run_mobile/pages/student/run_page.dart';
import 'package:smart_run_mobile/pages/teacher/main_page.dart';
import 'package:smart_run_mobile/services/api_service.dart';
import 'package:smart_run_mobile/services/student/app_state_service.dart';
import 'package:smart_run_mobile/services/student/connectivity_service.dart';
import 'package:smart_run_mobile/services/student/db_service.dart';
import 'package:smart_run_mobile/services/student/face_ml_service.dart';
import 'package:smart_run_mobile/services/student/location_service.dart';
import 'package:smart_run_mobile/utils/jwt_helper.dart';
import 'package:smart_run_mobile/widgets/app_dialog.dart';

final ValueNotifier<ThemeMode> themeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 初始化本地 SQLite（定位点、跑步会话状态持久化）
  await DbService.database;

  // 初始化 MediaPipe 人脸检测器（失败不阻断启动）
  try {
    await FaceMLService().initialize();
  } catch (_) {}

  // 全局崩溃捕获并上报到服务端
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    ApiService.reportCrash(details.exceptionAsString(), stack: details.stack?.toString());
  };
  runZonedGuarded(() {
    runApp(const MyApp());
  }, (error, stack) {
    ApiService.reportCrash(error.toString(), stack: stack.toString());
  });
  configLoading();
}

void configLoading() {
  EasyLoading.instance
    ..displayDuration = const Duration(milliseconds: 2000)
    ..indicatorType = EasyLoadingIndicatorType.fadingCircle
    ..loadingStyle = EasyLoadingStyle.dark
    ..indicatorSize = 45.0
    ..radius = 10.0
    ..progressColor = Colors.blue
    ..backgroundColor = Colors.white
    ..indicatorColor = Colors.blue
    ..textColor = Colors.blue
    ..maskColor = Colors.blue.withOpacity(0.5)
    ..userInteractions = false
    ..dismissOnTap = false;
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool _checking = true;
  String? _role;
  String? _recoveryRoute;
  int? _recoveryRunId;

  @override
  void initState() {
    super.initState();
    _loadTheme();
    _setupTokenExpiredHandler();
    _checkLogin();
    _checkAppVersion();
  }

  void _setupTokenExpiredHandler() {
    ApiService.onTokenExpired = () async {
      await ApiService.clearStoredToken();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('role');
      ApiService.clearToken();
      navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (route) => false,
      );
    };
  }

  /// 启动时检查是否有新版本，发现新版本提示用户更新。
  /// 使用 package_info_plus 读取自身版本做真实对比，避免硬编码导致每次启动都弹窗。
  Future<void> _checkAppVersion() async {
    try {
      final info = await ApiService.checkAppVersion();
      if (info == null || !mounted) return;
      final latest = (info['version'] ?? '').toString();
      if (latest.isEmpty) return;

      final pkg = await PackageInfo.fromPlatform();
      final current = pkg.version;

      if (!_isOlderVersion(current, latest)) return;

      final url = (info['url'] ?? '').toString();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog(
          context: context,
          builder: (ctx) => AppDialog(
            title: '发现新版本',
            message: '当前版本 $current，最新版本 $latest。建议升级到最新版本。',
            actions: [
              appDialogActionRow([
                appDialogButton(ctx, '暂不', onTap: () => Navigator.pop(ctx)),
                appDialogButton(ctx, '去下载', style: AppDialogActionStyle.primary, onTap: () async {
                  if (url.isNotEmpty) {
                    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                }),
              ]),
            ],
          ),
        );
      });
    } catch (_) {
      // 版本检查失败不影响启动
    }
  }

  /// 语义化版本号比较：a < b 返回 true。空值或异常降级为 false。
  /// 同时剥离 Flutter/C++ 的 build number 后缀（如 "1.0.1+1" → "1.0.1"）。
  bool _isOlderVersion(String current, String latest) {
    List<int> parse(String v) {
      try {
        final clean = v.split('+')[0];
        return clean.split('.').map((s) => int.tryParse(s) ?? 0).toList();
      } catch (_) {
        return [0, 0, 0];
      }
    }
    final a = parse(current);
    final b = parse(latest);
    final n = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < n; i++) {
      final ai = i < a.length ? a[i] : 0;
      final bi = i < b.length ? b[i] : 0;
      if (ai < bi) return true;
      if (ai > bi) return false;
    }
    return false;
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = prefs.getString('theme_mode') ?? 'system';
    themeNotifier.value = _parseThemeMode(mode);
  }

  Future<void> _checkLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final token = await ApiService.loadToken();
    final role = prefs.getString('role');

    if (token != null && token.isNotEmpty && role != null && role.isNotEmpty) {
      final decodedRole = JwtHelper.getRole(token);
      if (decodedRole == role) {
        ApiService.setToken(token);
        await AppStateService.setLastRole(role);
        await _loadRecoveryState(role);
        // 登录态有效时，尝试提交上次离线未结束的跑步记录
        _retryPendingEndRunsInBackground();
        setState(() {
          _role = role;
          _checking = false;
        });
        return;
      }
    }

    // 未登录时清空恢复状态，避免游客态误进入跑步页
    await AppStateService.clearAll();
    if (mounted) {
      setState(() => _checking = false);
    }
  }

  /// 读取异常退出前保存的路由与跑步会话，用于恢复。
  Future<void> _loadRecoveryState(String role) async {
    if (role != 'student') return;
    final lastRoute = await AppStateService.getLastRoute();
    final lastRunId = await AppStateService.getLastRunId();
    if (lastRoute == '/run-page' && lastRunId != null) {
      final session = await DbService.getActiveRunSession();
      if (session != null) {
        _recoveryRoute = lastRoute;
        _recoveryRunId = lastRunId;
      }
    }
  }

  ThemeMode _parseThemeMode(String mode) {
    switch (mode) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  /// 后台尝试提交离线未结束的跑步记录，不影响启动流程。
  Future<void> _retryPendingEndRunsInBackground() async {
    try {
      await ConnectivityService().checkNow();
      await LocationService.retryPendingEndRuns();
    } catch (_) {
      // 静默失败，网络恢复后由监听自动重试
    }
  }

  Widget _buildHome() {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_recoveryRoute == '/run-page' && _recoveryRunId != null) {
      return RunPage(recoverRunId: _recoveryRunId);
    }
    if (_role == 'student') {
      return const StudentMainPage();
    }
    if (_role == 'teacher' || _role == 'admin') {
      return const TeacherMainPage();
    }
    return const LoginPage();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (context, themeMode, child) {
        return MaterialApp(
          title: '逐光',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFFFD700),
              brightness: Brightness.light,
            ),
            scaffoldBackgroundColor: const Color(0xFFF5F6FA),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFFFD700),
              brightness: Brightness.dark,
            ),
            scaffoldBackgroundColor: const Color(0xFF121212),
          ),
          navigatorKey: navigatorKey,
          themeMode: themeMode,
          home: _buildHome(),
          builder: EasyLoading.init(),
        );
      },
    );
  }
}
