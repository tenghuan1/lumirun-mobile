import 'package:shared_preferences/shared_preferences.dart';

/// 应用状态持久化服务，用于异常退出后的恢复。
///
/// 保存当前路由路径、跑步会话 ID、用户角色等关键信息。
class AppStateService {
  static const _keyLastRoute = 'last_route';
  static const _keyLastRunId = 'last_run_id';
  static const _keyLastRole = 'last_role';
  static const _keySchoolId = 'school_id';

  /// 登录成功后保存归属学校 ID（多租户），跑步配置/围栏接口按此取本校数据。
  static Future<void> setSchoolId(int schoolId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keySchoolId, schoolId);
  }

  static Future<int?> getSchoolId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_keySchoolId);
  }

  /// 保存当前路由路径。
  static Future<void> setLastRoute(String route) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLastRoute, route);
  }

  static Future<String?> getLastRoute() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLastRoute);
  }

  static Future<void> clearLastRoute() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyLastRoute);
  }

  /// 保存最近一次跑步会话 ID。
  static Future<void> setLastRunId(int runId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLastRunId, runId);
  }

  static Future<int?> getLastRunId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_keyLastRunId);
  }

  static Future<void> clearLastRunId() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyLastRunId);
  }

  /// 保存最近一次登录角色，用于路由恢复时判断入口页。
  static Future<void> setLastRole(String role) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLastRole, role);
  }

  static Future<String?> getLastRole() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLastRole);
  }

  /// 用户主动退出登录时清空所有状态。
  static Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyLastRoute);
    await prefs.remove(_keyLastRunId);
    await prefs.remove(_keyLastRole);
    await prefs.remove(_keySchoolId);
  }
}
