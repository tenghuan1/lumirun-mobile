class ApiConstants {
  /// 服务器公网地址（通过 Nginx /api 代理到 Gateway）。
  /// 编译时通过 --dart-define=API_BASE_URL=https://your-domain/api 覆盖，
  /// 便于 dev/prod 环境切换与后续域名+正规证书上线。
  static const String apkBaseUrl = String.fromEnvironment(
    'APK_BASE_URL',
    defaultValue: 'https://39.105.93.228/apk',
  );

  static String baseUrl = const String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://39.105.93.228/api',
  );

  // ==================== 用户认证 ====================
  static String studentLogin = '$baseUrl/user/auth/student/login';
  static String teacherLogin = '$baseUrl/user/auth/teacher/login';
  static String studentInfo = '$baseUrl/user/auth/student/info';
  static String teacherInfo = '$baseUrl/user/auth/teacher/info';
  static String studentFace = '$baseUrl/user/auth/student/face';
  static String faceRegister = '$baseUrl/user/face/register';
  static String faceVerify = '$baseUrl/user/face/verify';
  static String faceStatus = '$baseUrl/user/face/status';
  static String faceDelete = '$baseUrl/user/face/delete';
  static String faceConsent = '$baseUrl/user/face/consent';
  static String studentDeleteAccount = '$baseUrl/user/auth/student/account/delete';
  static String studentFaceFeature = '$baseUrl/user/auth/student/face/feature';
  static String studentRegister = '$baseUrl/user/auth/student/register';
  static String studentPassword = '$baseUrl/user/auth/student/password';
  static String studentResetPassword = '$baseUrl/user/auth/student/reset-password';
  static String studentSetting = '$baseUrl/user/auth/student/setting';
  static String studentFeedback = '$baseUrl/user/auth/student/feedback';

  // ==================== 跑步轨迹 ====================
  static String startRun = '$baseUrl/run/trace/start';
  static String uploadPoints = '$baseUrl/run/trace/points';
  static String endRun = '$baseUrl/run/trace/end';
  static String abortRun = '$baseUrl/run/trace/abort';
  static String getTracePoints = '$baseUrl/run/trace/points';
  static String getRunRecord = '$baseUrl/run/trace';
  static String faceCheckMissed = '$baseUrl/run/trace/face-miss';

  // ==================== 人脸校验 ====================
  static String verifyFace = '$baseUrl/face/check/verify';
  static String verifyFaceByFeature = '$baseUrl/face/check/verify/feature';
  static String triggerFaceCheck = '$baseUrl/face/check/trigger';

  // ==================== 学校配置 ====================
  static String schoolConfig = '$baseUrl/school/config';
  static String schoolFence = '$baseUrl/school/config/fence';
  static String schoolRunConfig = '$baseUrl/school/config/run';

  // ==================== 学生统计 ====================
  static String studentRecords = '$baseUrl/stat/student/records';
  static String studentRecordDetail = '$baseUrl/stat/student/record';
  static String studentRunPlan = '$baseUrl/stat/student/plan';
  static String studentAppeal = '$baseUrl/stat/student/appeal';
  static String studentAppeals = '$baseUrl/stat/student/appeals';
  static String studentExemption = '$baseUrl/stat/student/exemption';
  static String studentExemptions = '$baseUrl/stat/student/exemptions';
  static String studentIncentives = '$baseUrl/stat/student/incentives';
  static String studentLeaderboard = '$baseUrl/stat/student/leaderboard';
  static String studentTrend = '$baseUrl/stat/student/trend';
  static String studentFaceManualCheck = '$baseUrl/stat/student/face-manual-check';
  static String teacherExemptions = '$baseUrl/stat/teacher/exemptions';
  static String teacherExemptionAudit = '$baseUrl/stat/teacher/exemption/audit';
  static String track = '$baseUrl/auth/track';

  // ==================== 教师统计 ====================
  static String teacherClasses = '$baseUrl/stat/teacher/classes';
  static String teacherRecords = '$baseUrl/stat/teacher/records';
  static String teacherAbnormal = '$baseUrl/stat/teacher/abnormal';
  static String teacherAppeals = '$baseUrl/stat/teacher/appeals';
  static String teacherAppealAudit = '$baseUrl/stat/teacher/appeal/audit';
  static String teacherRecordAudit = '$baseUrl/stat/teacher/record/audit';
  static String teacherRecordDetail = '$baseUrl/stat/teacher/record';
}
