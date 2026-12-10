import 'dart:convert';

class RunRecord {
  final int id;
  final int studentId;
  final String startTime;
  final String? endTime;
  final double? totalDistance;
  final int? totalTime;
  final double? avgSpeed;
  final int runStatus;
  final String? abnormalType;

  RunRecord({
    required this.id,
    required this.studentId,
    required this.startTime,
    this.endTime,
    this.totalDistance,
    this.totalTime,
    this.avgSpeed,
    required this.runStatus,
    this.abnormalType,
  });

  factory RunRecord.fromJson(Map<String, dynamic> json) {
    return RunRecord(
      id: _toInt(json['id']) ?? 0,
      studentId: _toInt(json['studentId']) ?? 0,
      startTime: _formatDateTime(json['startTime']),
      endTime: json['endTime'] != null ? _formatDateTime(json['endTime']) : null,
      totalDistance: json['totalDistance'] != null ? double.tryParse(json['totalDistance'].toString()) : null,
      totalTime: _toInt(json['totalTime']),
      avgSpeed: json['avgSpeed'] != null ? double.tryParse(json['avgSpeed'].toString()) : null,
      runStatus: _toInt(json['runStatus']) ?? 0,
      abnormalType: json['abnormalType']?.toString(),
    );
  }
}

class LocationPoint {
  final double longitude;
  final double latitude;
  final String locTime;
  final double? speed;
  final int? gpsAccuracy;

  /// 采样时刻的步频（步/分），用于服务端识别骑行/电动车代跑。
  /// 传感器不可用时为 null，服务端会按覆盖率跳过判定。
  final int? stepRate;

  LocationPoint({
    required this.longitude,
    required this.latitude,
    required this.locTime,
    this.speed,
    this.gpsAccuracy,
    this.stepRate,
  });

  Map<String, dynamic> toJson() {
    return {
      'longitude': longitude,
      'latitude': latitude,
      'locTime': locTime,
      'speed': speed,
      'gpsAccuracy': gpsAccuracy,
      'stepRate': stepRate,
    };
  }
}

class RunConfig {
  final int faceCheckInterval;
  final double minDistance;
  final double speedMin;
  final double speedMax;
  final int maxFaceFailCount;

  RunConfig({
    required this.faceCheckInterval,
    required this.minDistance,
    required this.speedMin,
    required this.speedMax,
    required this.maxFaceFailCount,
  });

  factory RunConfig.fromJson(Map<String, dynamic> json) {
    return RunConfig(
      faceCheckInterval: (json['faceCheckInterval'] as num?)?.toInt() ?? 5,
      minDistance: (json['minDistance'] as num?)?.toDouble() ?? 1.0,
      speedMin: (json['speedMin'] as num?)?.toDouble() ?? 6.0,
      speedMax: (json['speedMax'] as num?)?.toDouble() ?? 15.0,
      maxFaceFailCount: (json['maxFaceFailCount'] as num?)?.toInt() ?? 3,
    );
  }
}

class SchoolConfig {
  final int id;
  final String schoolName;
  final String? fenceJson;
  final RunConfig runConfig;

  SchoolConfig({
    required this.id,
    required this.schoolName,
    this.fenceJson,
    required this.runConfig,
  });

  factory SchoolConfig.fromJson(Map<String, dynamic> json) {
    return SchoolConfig(
      id: _toInt(json['id']) ?? 0,
      schoolName: json['schoolName']?.toString() ?? '',
      fenceJson: json['fenceJson']?.toString(),
      runConfig: RunConfig.fromJson(
        json['runConfig'] is String
            ? jsonDecode(json['runConfig']) as Map<String, dynamic>
            : Map<String, dynamic>.from(json['runConfig'] ?? {}),
      ),
    );
  }
}

int? _toInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is double) return value.toInt();
  return int.tryParse(value.toString());
}

String _formatDateTime(dynamic value) {
  if (value == null) return '';
  if (value is String) return value;
  if (value is List && value.length >= 6) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${value[0]}-${pad(value[1])}-${pad(value[2])} ${pad(value[3])}:${pad(value[4])}:${pad(value[5])}';
  }
  return value.toString();
}
