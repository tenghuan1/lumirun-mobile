import 'dart:io';
import 'package:smart_run_mobile/models/student/face.dart';
import 'package:smart_run_mobile/services/api_service.dart';

class FaceService {
  static const double _similarityThreshold = 0.35;

  static Future<FaceCheckResponse> verifyFace(int runId, File imageFile, {String? clientMeta}) async {
    return ApiService.verifyFace(runId, imageFile, clientMeta: clientMeta);
  }

  static bool isMatch(double score) {
    return score >= _similarityThreshold;
  }
}
