import 'dart:io';
import 'dart:developer' as developer;
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// 端侧人脸检测与静默活体服务（MediaPipe Tasks FaceLandmarker）。
///
/// 商业化合规考虑：
/// - 仅打包轻量 FaceLandmarker 模型（约 3.7MB），避免 APK 过度膨胀；
/// - 不在端侧提取/存储原始人脸特征向量，降低隐私合规风险；
/// - 活体检测依赖 MediaPipe blendshapes（eyeBlinkLeft/eyeBlinkRight）与
///   478 个面部关键点，通过后将图片上传至后端，由服务端完成特征提取与比对。
///
/// 之所以用 MediaPipe 替代 Google ML Kit：ML Kit 依赖 GMS，在 OPPO ColorOS
/// 等无 GMS 机型上检测不出人脸；MediaPipe 为纯本地推理，不依赖 GMS。
/// 推理本体在 Android 原生层（com.google.mediapipe:tasks-vision），
/// 通过 MethodChannel 调用（见 FaceLandmarkerHandler.kt）。
class FaceMLService {
  static final FaceMLService _instance = FaceMLService._internal();
  factory FaceMLService() => _instance;
  FaceMLService._internal();

  static const MethodChannel _channel =
      MethodChannel('com.smartrun.mobile/face_landmarker');
  static const String _modelAsset = 'assets/models/face_landmarker.task';

  bool _initialized = false;
  String? _modelPath;

  /// 把 FaceLandmarker 模型从 Flutter asset 拷贝到应用支持目录，
  /// 再交给原生层 createFromOptions（MediaPipe Java API 需要文件系统路径）。
  Future<void> initialize() async {
    if (_initialized) return;
    _modelPath ??= await _ensureModelFile();
    await _channel.invokeMethod<bool>('init', {'modelPath': _modelPath});
    _initialized = true;
  }

  Future<String> _ensureModelFile() async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/face_landmarker.task');
    if (!await file.exists() || await file.length() == 0) {
      final data = await rootBundle.load(_modelAsset);
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }
    return file.path;
  }

  Future<void> dispose() async {
    if (!_initialized) return;
    try {
      await _channel.invokeMethod('close');
    } catch (_) {}
    _initialized = false;
  }

  /// 对图片进行人脸检测 + 静默活体判断。
  ///
  /// [minFaceSize] 人脸框最短边占图片短边的最小比例，防止过小/不清晰的人脸。
  /// 活体条件：检测到且仅检测到 1 张人脸；双眼睁开概率均 ≥ [minEyeOpenProbability]；
  /// 人脸尺寸不小于 [minFaceSize]；头部姿态角度不过大。
  Future<FaceDetectionResult> detectAndCheckLiveness(
    File imageFile, {
    double minEyeOpenProbability = 0.25,
    double minFaceSize = 0.15,
  }) async {
    await initialize();
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'detect',
        {'imagePath': imageFile.path},
      );
      if (raw == null) {
        return FaceDetectionResult(success: false, message: '人脸检测服务异常: 原生层返回空结果');
      }
      final faces = (raw['faces'] as List?)?.cast<Map<Object?, Object?>>() ?? [];
      developer.log('MediaPipe 返回 faces=${raw['count']} '
          'imgSize=${raw['imageWidth']}x${raw['imageHeight']}', name: 'FaceML');
      return _validateFaces(
        faces,
        imageWidth: (raw['imageWidth'] as num?)?.toInt(),
        imageHeight: (raw['imageHeight'] as num?)?.toInt(),
        minEyeOpenProbability: minEyeOpenProbability,
        minFaceSize: minFaceSize,
      );
    } catch (e, s) {
      developer.log('MediaPipe detect 异常', error: e, stackTrace: s, name: 'FaceML');
      return FaceDetectionResult(success: false, message: '人脸检测服务异常: $e');
    }
  }

  /// 直接对图片文件做人脸检测 + 静默活体判断。
  /// 与 [detectAndCheckLiveness] 等价（MediaPipe 原生层统一从文件读取，
  /// 不再有 ML Kit InputImage 的取帧场景差异）。
  Future<FaceDetectionResult> detectAndCheckLivenessFromFile(
    File imageFile, {
    double minEyeOpenProbability = 0.25,
    double minFaceSize = 0.15,
  }) {
    return detectAndCheckLiveness(
      imageFile,
      minEyeOpenProbability: minEyeOpenProbability,
      minFaceSize: minFaceSize,
    );
  }

  FaceDetectionResult _validateFaces(
    List<Map<Object?, Object?>> faces, {
    int? imageWidth,
    int? imageHeight,
    required double minEyeOpenProbability,
    required double minFaceSize,
  }) {
    if (faces.isEmpty) {
      return FaceDetectionResult(success: false, message: '未检测到人脸，请将面部置于框内');
    }
    if (faces.length > 1) {
      return FaceDetectionResult(success: false, message: '检测到多张人脸，请保证只有一人入镜');
    }

    final face = faces.first;

    // 人脸尺寸校验：bbox = [x, y, w, h]（像素）
    if (imageWidth != null && imageHeight != null) {
      final bbox = (face['bbox'] as List?)?.cast<num>() ?? [];
      if (bbox.length == 4) {
        final imgShort = min(imageWidth, imageHeight);
        final boxShort = min(bbox[2].toDouble(), bbox[3].toDouble());
        if (boxShort / imgShort < minFaceSize) {
          return FaceDetectionResult(success: false, message: '人脸过小，请靠近摄像头');
        }
      }
    }

    // 静默活体：blendshape eyeBlink 表示"闭合程度"（1=闭眼），睁眼概率 = 1 - eyeBlink。
    // -1 表示原生层未取到该 blendshape，视为未知、放行（后端 MobileFaceNet 才是最终闸门）。
    final blinkLeft = (face['eyeBlinkLeft'] as num?)?.toDouble() ?? -1;
    final blinkRight = (face['eyeBlinkRight'] as num?)?.toDouble() ?? -1;
    final leftOpen = blinkLeft < 0 ? null : 1 - blinkLeft;
    final rightOpen = blinkRight < 0 ? null : 1 - blinkRight;
    if ((leftOpen != null && leftOpen < minEyeOpenProbability) ||
        (rightOpen != null && rightOpen < minEyeOpenProbability)) {
      return FaceDetectionResult(
        success: false,
        message: '活体检测未通过，请保持双眼睁开并正对屏幕',
      );
    }

    // 头部姿态校验：用关键点粗略估计（鼻尖应位于两外眼角中点附近、
    // 双眼连线倾角、鼻尖-眼-下巴纵向比例）。阈值刻意放宽，宁可放过不误杀。
    final pose = _checkHeadPose(face['points']);
    if (!pose) {
      return FaceDetectionResult(
        success: false,
        message: '请正对摄像头，避免过度侧脸或低头',
      );
    }

    return FaceDetectionResult(success: true);
  }

  /// 返回 true 表示姿态可接受。关键点缺失时直接放行。
  bool _checkHeadPose(Object? pointsRaw) {
    if (pointsRaw is! Map) return true;
    final nose = (pointsRaw['noseTip'] as List?)?.cast<num>();
    final left = (pointsRaw['leftEyeOuter'] as List?)?.cast<num>();
    final right = (pointsRaw['rightEyeOuter'] as List?)?.cast<num>();
    final chin = (pointsRaw['chin'] as List?)?.cast<num>();
    if (nose == null || left == null || right == null || chin == null) return true;

    final eyeMidX = (left[0].toDouble() + right[0].toDouble()) / 2;
    final eyeMidY = (left[1].toDouble() + right[1].toDouble()) / 2;
    final eyeDist = (right[0].toDouble() - left[0].toDouble()).abs();
    if (eyeDist < 1e-6) return true;

    // 侧脸（yaw）：鼻尖 x 相对两外眼角中点的偏移 / 眼宽
    final yawRatio = (nose[0].toDouble() - eyeMidX).abs() / eyeDist;
    if (yawRatio > 0.35) return false;

    // 歪头（roll）：双眼连线与水平线夹角
    final rollDeg = atan2(
      right[1].toDouble() - left[1].toDouble(),
      right[0].toDouble() - left[0].toDouble(),
    ).abs() *
        180 /
        pi;
    if (rollDeg > 30) return false;

    // 低头/抬头（pitch）：鼻尖在"眼-下巴"纵向区间的相对位置，正脸约 0.3~0.5
    final chinSpan = chin[1].toDouble() - eyeMidY;
    if (chinSpan > 1e-6) {
      final pitchRatio = (nose[1].toDouble() - eyeMidY) / chinSpan;
      if (pitchRatio < 0.15 || pitchRatio > 0.8) return false;
    }
    return true;
  }
}

class FaceDetectionResult {
  final bool success;
  final String message;

  FaceDetectionResult({
    required this.success,
    this.message = '',
  });
}
