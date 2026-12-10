class TeacherInfo {
  final int id;
  final String teacherNo;
  final String name;
  final int? role;

  TeacherInfo({required this.id, required this.teacherNo, required this.name, this.role});

  factory TeacherInfo.fromJson(Map<String, dynamic> json) {
    return TeacherInfo(
      id: json['id'] ?? 0,
      teacherNo: json['teacherNo'] ?? '',
      name: json['name'] ?? '',
      role: json['role'],
    );
  }
}

class LoginResponse {
  final int code;
  final String msg;
  final String? token;
  final bool needPasswordChange;
  /// 登录成功时后端返回的归属学校 ID（多租户）
  final int? schoolId;
  /// code=409（工号跨校重复且密码均匹配）时的候选学校列表
  final List<Map<String, dynamic>> schools;

  LoginResponse({required this.code, required this.msg, this.token, this.needPasswordChange = false, this.schoolId, this.schools = const []});

  factory LoginResponse.fromJson(Map<String, dynamic> json) {
    final dynamic data = json['data'];
    if (data is Map && data['schools'] is List) {
      return LoginResponse(
        code: json['code'] ?? 0,
        msg: json['msg'] ?? '',
        schools: (data['schools'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
      );
    }
    if (data is Map) {
      return LoginResponse(
        code: json['code'] ?? 0,
        msg: json['msg'] ?? '',
        token: data['token']?.toString(),
        needPasswordChange: data['needPasswordChange'] == true,
        schoolId: data['schoolId'] is num ? (data['schoolId'] as num).toInt() : null,
      );
    }
    return LoginResponse(
      code: json['code'] ?? 0,
      msg: json['msg'] ?? '',
      token: data?.toString(),
    );
  }
}
