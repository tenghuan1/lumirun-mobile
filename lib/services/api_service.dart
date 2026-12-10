import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:smart_run_mobile/constants/api_constants.dart';
import 'package:smart_run_mobile/models/student/user.dart' as student_model;
import 'package:smart_run_mobile/models/student/run.dart';
import 'package:smart_run_mobile/models/student/face.dart';
import 'package:smart_run_mobile/models/teacher/teacher.dart' as teacher_model;

class ApiService {
  static String? _token;
  static String? _refreshToken;
  static bool _isRefreshing = false;
  static VoidCallback? onTokenExpired;

  /// 使用安全存储（Keychain/Keystore）保存令牌，避免明文落盘。
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  static void setToken(String token) {
    _token = token;
  }

  static void clearToken() {
    _token = null;
  }

  static String? getToken() => _token;

  static Future<void> saveToken(String token) async {
    _token = token;
    await _secureStorage.write(key: 'token', value: token);
  }

  static Future<String?> loadToken() async {
    _token = await _secureStorage.read(key: 'token');
    return _token;
  }

  static Future<void> clearStoredToken() async {
    _token = null;
    await _secureStorage.delete(key: 'token');
  }

  static void setRefreshToken(String token) {
    _refreshToken = token;
  }

  static Future<void> saveRefreshToken(String token) async {
    _refreshToken = token;
    await _secureStorage.write(key: 'refreshToken', value: token);
  }

  static Future<String?> loadRefreshToken() async {
    _refreshToken = await _secureStorage.read(key: 'refreshToken');
    return _refreshToken;
  }

  static Future<void> clearRefreshToken() async {
    _refreshToken = null;
    await _secureStorage.delete(key: 'refreshToken');
  }

  /// 尝试使用 refreshToken 刷新访问令牌。
  /// 刷新成功返回 true 并更新 [_token]，失败返回 false。
  static Future<bool> _refreshAccessToken() async {
    if (_refreshToken == null) return false;
    if (_isRefreshing) return false;
    _isRefreshing = true;
    try {
      final response = await http
          .post(
            Uri.parse('${ApiConstants.baseUrl}/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': _refreshToken}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        if (result is Map<String, dynamic>) {
          final data = result['data'];
          final String? newToken;
          if (data is Map<String, dynamic>) {
            newToken = (data['token'] ?? data['accessToken'])?.toString();
          } else {
            newToken = (result['token'] ?? result['accessToken'])?.toString();
          }
          if (newToken != null && newToken.isNotEmpty) {
            await saveToken(newToken);
            return true;
          }
        }
      }
      return false;
    } catch (e) {
      return false;
    } finally {
      _isRefreshing = false;
    }
  }

  /// 发送 HTTP 请求并自动处理 401 令牌刷新和重试。
  static Future<http.Response> _request(
    Future<http.Response> Function() requestFn,
  ) async {
    var response = await requestFn();
    if (response.statusCode == 401) {
      final refreshed = await _refreshAccessToken();
      if (refreshed) {
        response = await requestFn();
      } else {
        onTokenExpired?.call();
        throw Exception('登录已过期，请重新登录');
      }
    }
    return response;
  }

  static void setBaseUrl(String url) {
    ApiConstants.baseUrl = url;
  }

  static Map<String, String> get headers {
    return {
      'Content-Type': 'application/json',
      if (_token != null) 'Authorization': 'Bearer $_token',
    };
  }

  /// 仅携带鉴权信息的请求头，用于 GET 等无 body 请求
  static Map<String, String> get authHeaders {
    return {
      if (_token != null) 'Authorization': 'Bearer $_token',
    };
  }

  static Map<String, dynamic> _parseResponse(http.Response response) {
    final bodyText = utf8.decode(response.bodyBytes);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final snippet = bodyText.length > 200
          ? bodyText.substring(0, 200)
          : bodyText;
      final detail = (response.reasonPhrase != null && response.reasonPhrase!.isNotEmpty)
          ? ' ${response.reasonPhrase}'
          : '';
      throw Exception('HTTP ${response.statusCode}$detail: $snippet');
    }
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map<String, dynamic>) {
        return body;
      }
      return {'code': 200, 'data': body, 'msg': 'success'};
    } catch (e) {
      final snippet = response.body.length > 200
          ? response.body.substring(0, 200)
          : response.body;
      throw Exception('响应解析失败, 状态码 ${response.statusCode}: $snippet');
    }
  }

  // ==================== 学生认证 ====================
  static Future<student_model.LoginResponse> studentLogin(String studentNo, String password, {int? schoolId}) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentLogin),
      headers: headers,
      body: jsonEncode({
        'studentNo': studentNo,
        'password': password,
        // 多校场景：409 选校后携带；后端按 Map<String,String> 接收，需传字符串
        if (schoolId != null) 'schoolId': '$schoolId',
      }),
    ));
    final result = _parseResponse(response);
    return student_model.LoginResponse.fromJson(result);
  }

  static Future<student_model.StudentInfo> getStudentInfo() async {
    final response = await _request(() => http.get(
      Uri.parse(ApiConstants.studentInfo),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取学生信息失败');
    }
    if (result['data'] == null) {
      throw Exception('学生信息为空');
    }
    return student_model.StudentInfo.fromJson(result['data'] as Map<String, dynamic>);
  }

  // ==================== 教师认证 ====================
  static Future<teacher_model.LoginResponse> teacherLogin(String teacherNo, String password, {int? schoolId}) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.teacherLogin),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'teacherNo': teacherNo,
        'password': password,
        if (schoolId != null) 'schoolId': '$schoolId',
      }),
    ));
    final result = _parseResponse(response);
    return teacher_model.LoginResponse.fromJson(result);
  }

  static Future<teacher_model.TeacherInfo> getTeacherInfo() async {
    final response = await _request(() => http.get(Uri.parse(ApiConstants.teacherInfo), headers: headers));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取教师信息失败');
    }
    if (result['data'] == null) {
      throw Exception('教师信息为空');
    }
    return teacher_model.TeacherInfo.fromJson(result['data'] as Map<String, dynamic>);
  }

  // ==================== 学生 - 人脸 ====================
  static Future<void> uploadFace(File imageFile) async {
    final request = http.MultipartRequest('POST', Uri.parse(ApiConstants.faceRegister));
    // MultipartRequest 会自动设置 Content-Type 为 multipart/form-data，不能覆盖为 application/json
    if (_token != null) {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    request.files.add(await http.MultipartFile.fromPath('file', imageFile.path));
    final streamedResponse = await request.send();
    final response = await http.Response.fromStream(streamedResponse);
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '上传人脸失败');
    }
  }

  /// 查询当前登录用户人脸注册状态。
  static Future<bool> getFaceStatus() async {
    final response = await _request(() => http.get(
      Uri.parse(ApiConstants.faceStatus),
      headers: authHeaders,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取人脸状态失败');
    }
    final data = result['data'];
    return data == true || data == 1 || data.toString() == 'true';
  }

  /// 删除当前用户的人脸数据（含人脸特征与原始人脸图片）。
  static Future<void> deleteFace() async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.faceDelete),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '删除人脸失败');
    }
  }

  /// 查询人脸采集同意状态（合规：敏感个人信息需单独明示同意）。
  static Future<bool> getFaceConsent() async {
    final response = await _request(() => http.get(
      Uri.parse(ApiConstants.faceConsent),
      headers: authHeaders,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取授权状态失败');
    }
    final data = result['data'];
    return data == true || data == 1 || data.toString() == 'true';
  }

  /// 同意/撤回人脸采集；撤回时服务端同步删除已采集的人脸数据。
  static Future<void> setFaceConsent(bool granted) async {
    final response = await _request(() => http.post(
      Uri.parse('${ApiConstants.faceConsent}?granted=$granted'),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '保存授权状态失败');
    }
  }

  /// 注销当前学生账号（删除人脸数据与账号）。
  static Future<void> deleteStudentAccount() async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentDeleteAccount),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '注销账号失败');
    }
  }

  /// 上传端侧提取的人脸特征向量（JSON 数组）。
  static Future<void> uploadFaceFeature(List<double> feature) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentFaceFeature),
      headers: headers,
      body: jsonEncode({'feature': feature}),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '上传人脸特征失败');
    }
  }

  /// 获取当前登录学生的人脸特征向量，未录入时返回 null。
  static Future<List<double>?> getMyFaceFeature() async {
    final response = await _request(() => http.get(
      Uri.parse(ApiConstants.studentFaceFeature),
      headers: authHeaders,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取人脸特征失败');
    }
    final data = result['data'];
    if (data == null) return null;
    final feature = data['feature'] ?? data;
    if (feature is List) {
      return feature.map((e) => double.parse(e.toString())).toList();
    }
    return null;
  }

  // ==================== 学生 - 跑步 ====================
  static Future<RunRecord> startRun(int schoolId) async {
    final response = await _request(() => http
        .post(
          Uri.parse('${ApiConstants.startRun}?schoolId=$schoolId'),
          headers: headers,
        )
        .timeout(const Duration(seconds: 15)));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '开始跑步失败');
    }
    if (result['data'] == null) {
      throw Exception('开始跑步返回数据为空');
    }
    return RunRecord.fromJson(result['data'] as Map<String, dynamic>);
  }

  static Future<void> uploadPoints(int runId, List<LocationPoint> points) async {
    final response = await _request(() => http
        .post(
          Uri.parse('${ApiConstants.uploadPoints}/$runId'),
          headers: headers,
          body: jsonEncode(points.map((p) => p.toJson()).toList()),
        )
        .timeout(const Duration(seconds: 20)));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '上传轨迹失败');
    }
  }

  static Future<RunRecord> endRun(int runId, {int? elapsedSeconds}) async {
    // 结束跑步需要批量落盘点位并上传 GPX，后端耗时较长，这里给到 60 秒，
    // 避免用户在前端看到 TimeoutException。
    // elapsedSeconds 为客户端净运动时长（已扣除暂停与核验期间），
    // 服务端据此计算总时长，保证跑步界面与成绩页显示一致。
    final query = (elapsedSeconds != null && elapsedSeconds > 0)
        ? '?elapsedSeconds=$elapsedSeconds'
        : '';
    final response = await _request(() => http
        .post(
          Uri.parse('${ApiConstants.endRun}/$runId$query'),
          headers: headers,
        )
        .timeout(const Duration(seconds: 60)));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '结束跑步失败');
    }
    if (result['data'] == null) {
      throw Exception('结束跑步返回数据为空');
    }
    return RunRecord.fromJson(result['data'] as Map<String, dynamic>);
  }

  static Future<void> abortRun(int runId, String abnormalType) async {
    final response = await _request(() => http
        .post(
          Uri.parse('${ApiConstants.abortRun}/$runId?abnormalType=$abnormalType'),
          headers: headers,
        )
        .timeout(const Duration(seconds: 15)));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '放弃跑步失败');
    }
  }

  static Future<List<LocationPoint>> getTracePoints(int runId) async {
    final response = await _request(() => http.get(
      Uri.parse('${ApiConstants.getTracePoints}/$runId'),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取轨迹失败');
    }
    final data = result['data'];
    if (data == null) return [];
    return (data as List).map((p) => LocationPoint(
      longitude: p['longitude'],
      latitude: p['latitude'],
      locTime: p['locTime'],
      speed: p['speed'],
      gpsAccuracy: p['gpsAccuracy'],
    )).toList();
  }

  static Future<FaceCheckResponse> verifyFace(int runId, File imageFile, {String? clientMeta}) async {
    final request = http.MultipartRequest('POST', Uri.parse(ApiConstants.faceVerify));
    // MultipartRequest 会自动设置 Content-Type 为 multipart/form-data，不能覆盖为 application/json
    if (_token != null) {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    request.fields['runId'] = runId.toString();
    if (clientMeta != null && clientMeta.isNotEmpty) {
      request.fields['clientMeta'] = clientMeta;
    }
    request.files.add(await http.MultipartFile.fromPath('file', imageFile.path));
    final streamedResponse = await request.send().timeout(const Duration(seconds: 20));
    final response = await http.Response.fromStream(streamedResponse).timeout(const Duration(seconds: 20));
    final result = _parseResponse(response);
    return FaceCheckResponse.fromJson(result);
  }

  /// 端侧已完成人脸比对后，将结果与可选抓拍图上报服务端。
  static Future<FaceCheckResponse> verifyFaceByFeature(
    int runId,
    File imageFile,
    List<double> feature,
    double score,
  ) async {
    final request = http.MultipartRequest('POST', Uri.parse(ApiConstants.verifyFaceByFeature));
    if (_token != null) {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    request.fields['runId'] = runId.toString();
    request.fields['feature'] = jsonEncode(feature);
    request.fields['score'] = score.toStringAsFixed(4);
    request.files.add(await http.MultipartFile.fromPath('file', imageFile.path));
    final streamedResponse = await request.send().timeout(const Duration(seconds: 20));
    final response = await http.Response.fromStream(streamedResponse).timeout(const Duration(seconds: 20));
    final result = _parseResponse(response);
    return FaceCheckResponse.fromJson(result);
  }

  // ==================== 学校配置 ====================
  static Future<SchoolConfig> getSchoolConfig(int schoolId) async {
    final response = await _request(() => http.get(
      Uri.parse('${ApiConstants.schoolConfig}/$schoolId'),
      headers: authHeaders,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取学校配置失败');
    }
    final data = result['data'];
    if (data == null) {
      throw Exception('学校配置为空');
    }
    if (data is String) {
      return SchoolConfig.fromJson(jsonDecode(data) as Map<String, dynamic>);
    }
    return SchoolConfig.fromJson(data as Map<String, dynamic>);
  }

  static Future<RunConfig> getRunConfig(int schoolId) async {
    final response = await _request(() => http.get(
      Uri.parse('${ApiConstants.schoolRunConfig}/$schoolId'),
      headers: authHeaders,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取跑步配置失败');
    }
    final data = result['data'];
    if (data == null) {
      throw Exception('跑步配置为空');
    }
    if (data is String) {
      return RunConfig.fromJson(jsonDecode(data) as Map<String, dynamic>);
    }
    return RunConfig.fromJson(data as Map<String, dynamic>);
  }

  // ==================== 学生 - 设置与反馈 ====================
  static Future<void> changePassword(String oldPassword, String newPassword) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentPassword),
      headers: headers,
      body: jsonEncode({'oldPassword': oldPassword, 'newPassword': newPassword}),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '修改密码失败');
    }
  }

  static Future<String> getSetting(String key) async {
    final response = await _request(() => http.get(
      Uri.parse('${ApiConstants.studentSetting}?key=$key'),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取设置失败');
    }
    return result['data']?.toString() ?? '';
  }

  static Future<void> saveSetting(String key, String value) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentSetting),
      headers: headers,
      body: jsonEncode({'key': key, 'value': value}),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '保存设置失败');
    }
  }

  static Future<void> submitFeedback(String content) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentFeedback),
      headers: headers,
      body: jsonEncode({'content': content}),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '提交反馈失败');
    }
  }

  // ==================== 学生 - 统计 ====================
  static Future<List<Map<String, dynamic>>> getStudentRecords(int page, int size, {String filter = 'all'}) async {
    final response = await _request(() => http.get(
      Uri.parse('${ApiConstants.studentRecords}?filter=$filter&page=$page&size=$size'),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取跑步记录失败');
    }
    final data = result['data'];
    if (data == null) return [];
    if (data is List) {
      return data.cast<Map<String, dynamic>>();
    }
    if (data is Map && data['records'] is List) {
      return (data['records'] as List).cast<Map<String, dynamic>>();
    }
    return [];
  }

  static Future<Map<String, dynamic>> getStudentRunPlan() async {
    final response = await _request(() => http.get(
      Uri.parse(ApiConstants.studentRunPlan),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取跑步计划失败');
    }
    return (result['data'] as Map<String, dynamic>?) ?? {};
  }

  static Future<void> submitAppeal(int runId, String content, {String? images}) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentAppeal),
      headers: headers,
      body: jsonEncode({'runId': runId, 'content': content, 'images': images}),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '提交申诉失败');
    }
  }

  static Future<List<Map<String, dynamic>>> getStudentAppeals() async {
    final response = await _request(() => http.get(
      Uri.parse(ApiConstants.studentAppeals),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '获取申诉记录失败');
    }
    final data = result['data'];
    if (data == null) return [];
    if (data is List) {
      return data.cast<Map<String, dynamic>>();
    }
    return [];
  }

  // ==================== 教师 - 统计 ====================
  static Future<List<Map<String, dynamic>>> getTeacherClasses() async {
    final response = await _request(() => http.get(Uri.parse(ApiConstants.teacherClasses), headers: headers));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取班级失败');
    final data = result['data'];
    if (data == null) return [];
    return (data as List).cast<Map<String, dynamic>>();
  }

  static Future<List<Map<String, dynamic>>> getTeacherRecords({
    int? gradeYear,
    String? className,
    int? runStatus,
    String? studentName,
    int page = 1,
    int size = 20,
  }) async {
    final params = <String, String>{'page': '$page', 'size': '$size'};
    if (gradeYear != null) params['gradeYear'] = '$gradeYear';
    if (className != null && className.isNotEmpty) params['className'] = className;
    if (runStatus != null) params['runStatus'] = '$runStatus';
    if (studentName != null && studentName.isNotEmpty) params['studentName'] = studentName;
    final uri = Uri.parse(ApiConstants.teacherRecords).replace(queryParameters: params);
    final response = await _request(() => http.get(uri, headers: headers));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取记录失败');
    final data = result['data'];
    if (data == null) return [];
    return (data as List).cast<Map<String, dynamic>>();
  }

  static Future<List<Map<String, dynamic>>> getTeacherRecordsAll({
    int? gradeYear,
    String? className,
    String? studentName,
    int pageSize = 200,
  }) async {
    final result = <Map<String, dynamic>>[];
    int page = 1;
    while (true) {
      final list = await getTeacherRecords(
        gradeYear: gradeYear,
        className: className,
        studentName: studentName,
        page: page,
        size: pageSize,
      );
      if (list.isEmpty) break;
      result.addAll(list);
      if (list.length < pageSize) break;
      page++;
    }
    return result;
  }

  static Future<List<Map<String, dynamic>>> getTeacherAbnormalRecords({
    int? gradeYear,
    String? className,
    String? studentName,
    int page = 1,
    int size = 20,
  }) async {
    final params = <String, String>{'page': '$page', 'size': '$size'};
    if (gradeYear != null) params['gradeYear'] = '$gradeYear';
    if (className != null && className.isNotEmpty) params['className'] = className;
    if (studentName != null && studentName.isNotEmpty) params['studentName'] = studentName;
    final uri = Uri.parse(ApiConstants.teacherAbnormal).replace(queryParameters: params);
    final response = await _request(() => http.get(uri, headers: headers));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取异常记录失败');
    final data = result['data'];
    if (data == null) return [];
    return (data as List).cast<Map<String, dynamic>>();
  }

  static Future<List<Map<String, dynamic>>> getTeacherAppeals({
    int? gradeYear,
    String? className,
    int? status,
    String? studentName,
    int page = 1,
    int size = 20,
  }) async {
    final params = <String, String>{'page': '$page', 'size': '$size'};
    if (gradeYear != null) params['gradeYear'] = '$gradeYear';
    if (className != null && className.isNotEmpty) params['className'] = className;
    if (status != null) params['status'] = '$status';
    if (studentName != null && studentName.isNotEmpty) params['studentName'] = studentName;
    final uri = Uri.parse(ApiConstants.teacherAppeals).replace(queryParameters: params);
    final response = await _request(() => http.get(uri, headers: headers));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取申诉失败');
    final data = result['data'];
    if (data == null) return [];
    return (data as List).cast<Map<String, dynamic>>();
  }

  static Future<void> auditAppeal(int appealId, int status, String? remark) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.teacherAppealAudit),
      headers: headers,
      body: jsonEncode({'appealId': appealId, 'status': status, 'remark': remark}),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '审核失败');
  }

  static Future<void> auditRunRecord(int runId, int action, String? remark) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.teacherRecordAudit),
      headers: headers,
      body: jsonEncode({'runId': runId, 'action': action, 'remark': remark}),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '操作失败');
  }

  static Future<Map<String, dynamic>> getRunRecordDetail(int runId) async {
    final response = await _request(() => http.get(
      Uri.parse('${ApiConstants.teacherRecordDetail}/$runId'),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取详情失败');
    return (result['data'] as Map<String, dynamic>?) ?? {};
  }

  /// 学生查看自己的跑步记录详情（后端校验归属，仅返回本人数据）。
  static Future<Map<String, dynamic>> getStudentRunRecordDetail(int runId) async {
    final response = await _request(() => http.get(
      Uri.parse('${ApiConstants.studentRecordDetail}/$runId'),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取详情失败');
    return (result['data'] as Map<String, dynamic>?) ?? {};
  }

  /// 上报崩溃/异常到服务端（静默失败，不阻塞业务）。
  static Future<void> reportCrash(String message, {String? stack}) async {
    try {
      await http
          .post(
            Uri.parse('${ApiConstants.baseUrl}/auth/crash-report'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'platform': Platform.operatingSystem,
              'appVersion': '1.0.0',
              'message': message,
              'stack': stack ?? '',
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // 上报失败忽略
    }
  }

  /// 检查是否有新版本。返回 null 表示检查失败或无版本信息。
  static Future<Map<String, dynamic>?> checkAppVersion() async {
    try {
      final response = await http
          .get(
            Uri.parse('${ApiConstants.baseUrl}/auth/app-version'),
            headers: {'Content-Type': 'application/json'},
          )
          .timeout(const Duration(seconds: 10));
      final result = _parseResponse(response);
      if (result['code'] == 200 && result['data'] is Map) {
        return result['data'] as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  // ==================== 免测流程（#8） ====================
  static Future<void> submitExemption(Map<String, dynamic> body) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentExemption),
      headers: headers,
      body: jsonEncode(body),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) {
      throw Exception(result['msg'] ?? '提交免测申请失败');
    }
  }

  static Future<List<Map<String, dynamic>>> getStudentExemptions() async {
    final response = await _request(() => http.get(
      Uri.parse(ApiConstants.studentExemptions),
      headers: authHeaders,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取免测记录失败');
    final data = result['data'];
    if (data == null) return [];
    return (data as List).cast<Map<String, dynamic>>();
  }

  static Future<List<Map<String, dynamic>>> getTeacherExemptions({int? status, int page = 1, int size = 20}) async {
    final params = <String, String>{'page': '$page', 'size': '$size'};
    if (status != null) params['status'] = '$status';
    final uri = Uri.parse(ApiConstants.teacherExemptions).replace(queryParameters: params);
    final response = await _request(() => http.get(uri, headers: authHeaders));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取免测申请失败');
    final data = result['data'];
    if (data == null) return [];
    return (data as List).cast<Map<String, dynamic>>();
  }

  static Future<void> auditExemption(int exemptionId, int status, String? remark) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.teacherExemptionAudit),
      headers: headers,
      body: jsonEncode({'exemptionId': exemptionId, 'status': status, 'remark': remark}),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '审核失败');
  }

  // ==================== 激励留存（#12） ====================
  static Future<Map<String, dynamic>> getStudentIncentives() async {
    final response = await _request(() => http.get(
      Uri.parse(ApiConstants.studentIncentives),
      headers: authHeaders,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取激励数据失败');
    return (result['data'] as Map<String, dynamic>?) ?? {};
  }

  static Future<List<Map<String, dynamic>>> getLeaderboard({String period = 'week', int limit = 20, String scope = 'school'}) async {
    final response = await _request(() => http.get(
      Uri.parse('${ApiConstants.studentLeaderboard}?period=$period&scope=$scope&limit=$limit'),
      headers: authHeaders,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取排行榜失败');
    final data = result['data'];
    if (data == null) return [];
    return (data as List).cast<Map<String, dynamic>>();
  }

  /// 近 N 周跑量趋势（按周聚合，用于个人数据可视化）。
  static Future<List<Map<String, dynamic>>> getStudentTrend({int weeks = 8}) async {
    final response = await _request(() => http.get(
      Uri.parse('${ApiConstants.studentTrend}?weeks=$weeks'),
      headers: authHeaders,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '获取趋势数据失败');
    final data = result['data'];
    if (data == null) return [];
    return (data as List).cast<Map<String, dynamic>>();
  }

  /// 人脸核验失败时申请教师现场人工核验（合规替代通道）。
  static Future<void> requestFaceManualCheck(int runId, {String? note}) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentFaceManualCheck),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'runId': runId, if (note != null && note.isNotEmpty) 'note': note}),
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '提交失败');
  }

  /// 锁屏期间多次提醒仍未响应人脸核验：上报服务端转为人工复核，避免直接作废。
  static Future<void> reportFaceCheckMissed(int runId) async {
    final response = await _request(() => http.post(
      Uri.parse('${ApiConstants.faceCheckMissed}/$runId'),
      headers: headers,
    ));
    final result = _parseResponse(response);
    if (result['code'] != 200) throw Exception(result['msg'] ?? '上报失败');
  }

  /// 忘记密码：凭学号 + 姓名 + 班级自助重置为初始密码。
  /// 返回后端原始 Result（code=200 成功、400 校验不通过、409 多校需选校、429 频率限制）。
  static Future<Map<String, dynamic>> resetStudentPassword({
    required String studentNo,
    required String name,
    required String className,
    int? schoolId,
  }) async {
    final response = await _request(() => http.post(
      Uri.parse(ApiConstants.studentResetPassword),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'studentNo': studentNo,
        'name': name,
        'className': className,
        if (schoolId != null) 'schoolId': '$schoolId',
      }),
    ));
    return _parseResponse(response);
  }

  // ==================== 行为埋点（#14） ====================
  /// 批量上报行为事件；静默失败，绝不阻塞业务流程。
  static Future<void> trackEvents(List<Map<String, dynamic>> events) async {
    if (events.isEmpty) return;
    try {
      await http
          .post(
            Uri.parse(ApiConstants.track),
            headers: {
              'Content-Type': 'application/json',
              if (_token != null) 'Authorization': 'Bearer $_token',
            },
            body: jsonEncode({
              'device': '${Platform.operatingSystem}-${Platform.operatingSystemVersion}',
              'events': events,
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // 埋点失败忽略
    }
  }

  static Future<void> track(String event, {Map<String, dynamic>? props}) async {
    await trackEvents([
      {'event': event, 'props': props ?? {}, 'ts': DateTime.now().millisecondsSinceEpoch},
    ]);
  }
}
