import 'dart:convert';

class JwtHelper {
  static Map<String, dynamic>? decodePayload(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payload = utf8.decode(base64Url.decode(normalized));
      return jsonDecode(payload) as Map<String, dynamic>?;
    } catch (e) {
      return null;
    }
  }

  static String? getRole(String token) {
    final payload = decodePayload(token);
    return payload?['role']?.toString();
  }

  static int? getUserId(String token) {
    final payload = decodePayload(token);
    final userId = payload?['userId'];
    if (userId is int) return userId;
    if (userId is String) return int.tryParse(userId);
    return null;
  }

  /// 从 token 解析归属学校 ID（多租户）。token 是权威来源，
  /// 覆盖安装/自动登录场景无需重新登录即可拿到正确学校。
  static int? getSchoolId(String token) {
    final payload = decodePayload(token);
    final sid = payload?['schoolId'];
    if (sid is int) return sid;
    if (sid is String) return int.tryParse(sid);
    return null;
  }
}
