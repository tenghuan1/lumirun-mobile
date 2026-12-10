class StudentInfo {
  final int id;
  final String studentNo;
  final String name;
  final String? className;
  final String? schoolName;
  final int gender;
  final int faceStatus;
  final String? faceImageUrl;

  StudentInfo({
    required this.id,
    required this.studentNo,
    required this.name,
    this.className,
    this.schoolName,
    this.gender = 0,
    required this.faceStatus,
    this.faceImageUrl,
  });

  factory StudentInfo.fromJson(Map<String, dynamic> json) {
    return StudentInfo(
      id: json['id'],
      studentNo: json['studentNo'],
      name: json['name'],
      className: json['className'],
      schoolName: json['schoolName'],
      gender: json['gender'] ?? 0,
      faceStatus: json['faceStatus'],
      faceImageUrl: json['faceImageUrl'],
    );
  }
}

class LoginResponse {
  final int code;
  final String msg;
  final String? data;
  final bool needPasswordChange;
  /// 登录成功时后端返回的归属学校 ID（多租户），用于跑步配置/围栏接口取本校数据。
  final int? schoolId;
  /// code=409（学号跨校重复且密码均匹配）时，后端返回的候选学校列表
  /// [{schoolId, schoolName}]，登录页需弹出选择后带 schoolId 重试。
  final List<Map<String, dynamic>> schools;

  LoginResponse({
    required this.code,
    required this.msg,
    this.data,
    this.needPasswordChange = false,
    this.schoolId,
    this.schools = const [],
  });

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
        code: json['code'],
        msg: json['msg'],
        data: data['token']?.toString(),
        needPasswordChange: data['needPasswordChange'] == true,
        schoolId: data['schoolId'] is num ? (data['schoolId'] as num).toInt() : null,
      );
    }
    return LoginResponse(
      code: json['code'],
      msg: json['msg'],
      data: data,
    );
  }
}
