class FaceCheckRecord {
  final int id;
  final int runId;
  final int studentId;
  final String checkTime;
  final double? similarScore;
  final int checkResult;
  final String? checkImageUrl;

  FaceCheckRecord({
    required this.id,
    required this.runId,
    required this.studentId,
    required this.checkTime,
    this.similarScore,
    required this.checkResult,
    this.checkImageUrl,
  });

  factory FaceCheckRecord.fromJson(Map<String, dynamic> json) {
    return FaceCheckRecord(
      id: json['id'],
      runId: json['runId'],
      // 兼容新 run_verify_logs 表的 userId / verifyResult / verifyTime / imageUrl 字段
      studentId: json['studentId'] ?? json['userId'],
      checkTime: json['checkTime'] ?? json['verifyTime'],
      similarScore: json['similarScore'] != null ? double.parse(json['similarScore'].toString()) : null,
      checkResult: json['checkResult'] ?? json['verifyResult'],
      checkImageUrl: json['checkImageUrl'] ?? json['imageUrl'],
    );
  }
}

class FaceCheckResponse {
  final int code;
  final String msg;
  final FaceCheckRecord? data;

  FaceCheckResponse({
    required this.code,
    required this.msg,
    this.data,
  });

  factory FaceCheckResponse.fromJson(Map<String, dynamic> json) {
    return FaceCheckResponse(
      code: json['code'],
      msg: json['msg'],
      data: json['data'] != null ? FaceCheckRecord.fromJson(json['data']) : null,
    );
  }
}
