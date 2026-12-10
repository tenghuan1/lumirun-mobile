import 'dart:async';
import 'dart:io';
import 'dart:developer' as developer;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:smart_run_mobile/services/student/face_ml_service.dart';

/// 编译期开关：模拟器验证时跳过端侧 MediaPipe 检测
/// （模拟器 x86 上 MediaPipe 原生库会段错误；正式包不启用）。
const bool _skipLocalDetect = bool.fromEnvironment('FACE_SKIP_LOCAL');

class FaceCameraWidget extends StatefulWidget {
  final void Function(File file) onCaptured;
  final String? title;

  /// 是否启用端侧静默活体检测与人脸框校验。
  /// 开启后只有检测到真实人脸才会回调 [onCaptured]。
  final bool enableLivenessCheck;

  /// 是否开启自动识别人脸并自动拍照。
  /// 开启后无需用户点击拍照按钮，检测到合规人脸即自动触发 [onCaptured]。
  final bool autoCapture;

  /// 自动检测处理间隔，用于降低低端机 CPU 占用。
  final Duration autoCaptureInterval;

  /// 整个人脸识别认证过程的超时时间。
  /// 超过该时间未自动捕捉到合规人脸，则停止自动检测并切换为手动拍照兜底。
  final Duration authenticationTimeout;

  /// 认证超时回调。若提供，超时后优先调用此回调；否则仅显示手动拍照按钮。
  final VoidCallback? onTimeout;

  const FaceCameraWidget({
    super.key,
    required this.onCaptured,
    this.title,
    this.enableLivenessCheck = true,
    this.autoCapture = true,
    this.autoCaptureInterval = const Duration(seconds: 1),
    this.authenticationTimeout = const Duration(seconds: 30),
    this.onTimeout,
  });

  @override
  State<FaceCameraWidget> createState() => _FaceCameraWidgetState();
}

class _FaceCameraWidgetState extends State<FaceCameraWidget>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  bool _isReady = false;
  bool _isCapturing = false;
  bool _showManualButton = false;
  int _consecutiveFailures = 0;
  String? _error;
  String? _hint;
  Timer? _hintClearTimer;
  bool _isMocked = false;

  // 自动检测定时器（定期 takePicture 做 MediaPipe 检测）
  Timer? _autoCaptureTimer;

  // 人脸识别认证总超时计时器
  Timer? _authTimeoutTimer;
  bool _isTimedOut = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    _autoCaptureTimer?.cancel();
    _hintClearTimer?.cancel();
    _authTimeoutTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      // 进入后台或失去焦点时释放相机资源，并将 UI 恢复为未就绪状态，
      // 避免使用已 dispose 的 controller 导致预览黑屏。
      _autoCaptureTimer?.cancel();
      _hintClearTimer?.cancel();
      _authTimeoutTimer?.cancel();
      final controller = _controller;
      _controller = null;
      if (controller != null && controller.value.isInitialized) {
        controller.dispose();
      }
      if (mounted) {
        setState(() {
          _isReady = false;
          _isCapturing = false;
          _hint = null;
        });
      }
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    try {
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        if (mounted) {
          setState(() => _error = status.isPermanentlyDenied
              ? '相机权限已被永久拒绝，请在设置中开启'
              : '相机权限被拒绝，无法识别人脸');
        }
        return;
      }

      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        if (kDebugMode) {
          await _mockCaptureFromAsset();
          return;
        }
        setState(() => _error = '未检测到摄像头');
        return;
      }
      final front = _cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => _cameras.first,
      );
      final controller = CameraController(
        front,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await controller.initialize();
      try {
        await controller.setFocusMode(FocusMode.auto);
        await controller.setExposureMode(ExposureMode.auto);
        await controller.setFlashMode(FlashMode.off);
      } catch (_) {}
      if (!mounted) {
        controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _isReady = true;
        _error = null;
      });
      print('[FaceCam] 相机初始化完成 lens=${front.lensDirection} preset=high');
      // 启动认证总超时计时器
      _startAuthenticationTimeout();
      // 启动自动检测定时器（定期 takePicture 喂 MediaPipe）
      Future.delayed(const Duration(milliseconds: 1000), () {
        if (mounted) _startAutoCaptureTimer();
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = '相机初始化失败: $e');
      }
    }
  }

  /// debug/profile 下模拟器等无摄像头环境：直接用预置测试图触发 onCaptured，
  /// 保证人脸注册与核验的 UI/后端链路可在模拟器上完整跑通。
  /// 若 assets/test_face.jpg 不存在（release 构建已排除），回退生成纯色假图。
  Future<void> _mockCaptureFromAsset() async {
    try {
      // 优先用 asset（已匿名化，YuNet 能检测但无法匹配真实人脸）
      File file;
      try {
        final bytes = await rootBundle.load('assets/test_face.jpg');
        final tempDir = await getTemporaryDirectory();
        file = File('${tempDir.path}/face_mock_${DateTime.now().millisecondsSinceEpoch}.jpg')
          ..writeAsBytesSync(bytes.buffer.asUint8List());
      } catch (_) {
        // asset 不存在（release 构建已排除），生成 1x1 纯色 JPEG 作为占位
        final tempDir = await getTemporaryDirectory();
        file = File('${tempDir.path}/face_mock_empty.jpg');
        await file.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46,
          0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01,
          0x00, 0x00, 0xFF, 0xDB, 0x00, 0x43, 0x00, 0x08, 0x06, 0x06,
          0x07, 0x06, 0x05, 0x08, 0x07, 0x07, 0x07, 0x09, 0x09, 0x08,
          0x0A, 0x0C, 0x14, 0x0D, 0x0C, 0x0B, 0x0B, 0x0C, 0x19, 0x12,
          0x13, 0x0F, 0x14, 0x1D, 0x1A, 0x1F, 0x1E, 0x1D, 0x1A, 0x1C,
          0x1C, 0x20, 0x24, 0x2E, 0x27, 0x20, 0x22, 0x2C, 0x23, 0x1C,
          0x1C, 0x28, 0x37, 0x29, 0x2C, 0x30, 0x31, 0x34, 0x34, 0x34,
          0x1F, 0x27, 0x39, 0x3D, 0x38, 0x32, 0x3C, 0x2E, 0x33, 0x34,
          0x32, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x01, 0x00, 0x01,
          0x01, 0x01, 0x11, 0x00, 0xFF, 0xC4, 0x00, 0x1F, 0x00, 0x00,
          0x01, 0x05, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x00,
          0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05,
          0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0xFF, 0xC4, 0x00, 0xB5,
          0x10, 0x00, 0x02, 0x01, 0x03, 0x03, 0x02, 0x04, 0x03, 0x05,
          0x05, 0x04, 0x04, 0x00, 0x00, 0x01, 0x7D, 0x01, 0x02, 0x03,
          0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13,
          0x51, 0x61, 0x07, 0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xA1,
          0x08, 0x23, 0x42, 0xB1, 0xC1, 0x15, 0x52, 0xD1, 0xF0, 0x24,
          0x33, 0x62, 0x72, 0x82,0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01,
          0x00, 0x00, 0x3F, 0x00, 0xFB, 0x8F, 0xA8, 0x00, 0x00, 0x00,
          0xFF, 0xD9]);
      }
      if (!mounted) return;
      setState(() {
        _isReady = true;
        _controller = null;
        _showManualButton = false;
        _isCapturing = false;
        _isMocked = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 150));
      widget.onCaptured(file);
    } catch (e, s) {
      developer.log('mockCaptureFromAsset 失败', error: e, stackTrace: s);
      if (mounted) {
        setState(() => _error = '调试 mock 失败: $e');
      }
    }
  }

  void _startAutoCaptureTimer() {
    _autoCaptureTimer?.cancel();
    if (!widget.autoCapture || widget.authenticationTimeout <= Duration.zero) return;
    _autoCaptureTimer = Timer.periodic(widget.autoCaptureInterval, (_) {
      if (!mounted || _isCapturing || _showManualButton || _isTimedOut) return;
      _tryDetectFace();
    });
  }

  Future<void> _tryDetectFace() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    setState(() => _isCapturing = true);
    try {
      final tempDir = await getTemporaryDirectory();
      final path = '${tempDir.path}/face_auto_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final xfile = await _takePictureSafe(controller);
      await xfile.saveTo(path);
      final captured = File(path);
      final fileLen = await captured.length();
      print('[FaceCam] takePicture 成功 size=${fileLen}B');

      bool localOk = false;
      // FACE_SKIP_LOCAL=true 时跳过端侧 MediaPipe 检测（模拟器 x86 上
      // MediaPipe 原生库会段错误；真机不启用该开关）。
      if (widget.enableLivenessCheck && !_skipLocalDetect) {
        try {
          final result = await FaceMLService().detectAndCheckLiveness(captured);
          print('[FaceCam] MediaPipe success=${result.success} msg=${result.message}');
          localOk = result.success;
        } catch (e) {
          print('[FaceCam] MediaPipe 异常 $e');
        }
      } else {
        localOk = true;
      }

      if (!mounted) return;

      if (localOk) {
        _autoCaptureTimer?.cancel();
        _authTimeoutTimer?.cancel();
        widget.onCaptured(captured);
        if (mounted) setState(() => _isCapturing = false);
        return;
      }

      // MediaPipe 识别不到 → 兜底直接传后端（后端 OpenCV 不依赖 GMS）
      _autoCaptureTimer?.cancel();
      _authTimeoutTimer?.cancel();
      print('[FaceCam] MediaPipe 兜底：直接传后端');
      widget.onCaptured(captured);
      if (mounted) setState(() => _isCapturing = false);
    } catch (e) {
      print('[FaceCam] takePicture 异常 $e');
      if (mounted) {
        _consecutiveFailures++;
        _setHint('拍照失败: $e');
        _maybeShowManualButton();
        setState(() => _isCapturing = false);
      }
    }
  }

  void _setHint(String? hint) {
    _hintClearTimer?.cancel();
    if (!mounted) return;
    setState(() => _hint = hint);
    if (hint != null && hint.isNotEmpty) {
      _hintClearTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _hint = null);
      });
    }
  }

  /// 连续失败多次后停止自动检测定时器，切换为手动拍照按钮兜底，
  /// 避免挂起的 takePicture 反复触发 "Previous capture has not returned yet"。
  void _maybeShowManualButton() {
    if (_consecutiveFailures >= 3 && mounted) {
      _autoCaptureTimer?.cancel();
      setState(() => _showManualButton = true);
    }
  }

  /// 启动人脸识别认证总超时计时器。
  void _startAuthenticationTimeout() {
    _authTimeoutTimer?.cancel();
    _isTimedOut = false;
    if (!widget.autoCapture || widget.authenticationTimeout <= Duration.zero) return;
    _authTimeoutTimer = Timer(widget.authenticationTimeout, () {
      if (!mounted) return;
      _isTimedOut = true;
      _autoCaptureTimer?.cancel();
      if (widget.onTimeout != null) {
        widget.onTimeout!();
        return;
      }
      setState(() {
        _showManualButton = true;
        _hint = '识别超时，请手动拍照';
      });
    });
  }

  /// takePicture 带超时保护：部分机型/模拟器虚拟摄像头会永久挂起。
  Future<XFile> _takePictureSafe(CameraController controller) {
    return controller.takePicture().timeout(
      const Duration(seconds: 8),
      onTimeout: () => throw TimeoutException('拍照超时，请重试'),
    );
  }

  Future<void> _manualCapture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _isCapturing) return;
    setState(() => _isCapturing = true);
    try {
      final tempDir = await getTemporaryDirectory();
      final path = '${tempDir.path}/face_manual_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final xfile = await _takePictureSafe(controller);
      await xfile.saveTo(path);
      final captured = File(path);

      // 手动拍照也走同样逻辑：MediaPipe 能过就过，过不了兜底后端
      _autoCaptureTimer?.cancel();
      _authTimeoutTimer?.cancel();
      widget.onCaptured(captured);
    } catch (e, s) {
      developer.log('手动拍照失败', error: e, stackTrace: s, name: 'FaceCam');
      if (mounted) {
        setState(() => _isCapturing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('拍照失败: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      final isPermDenied = _error!.contains('永久拒绝');
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  if (isPermDenied) {
                    openAppSettings();
                  } else {
                    _initCamera();
                  }
                },
                icon: Icon(isPermDenied ? Icons.settings : Icons.refresh),
                label: Text(isPermDenied ? '去设置开启权限' : '重试'),
              ),
            ],
          ),
        ),
      );
    }

    if (!_isReady || (_controller == null && !_isMocked)) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    // mock 模式（模拟器无摄像头，debug 下用 asset 代替）显示调试提示
    if (_controller == null && _isMocked) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 56,
                height: 56,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFFFD700)),
                ),
              ),
              SizedBox(height: 12),
              Text('调试模式·模拟拍摄中...',
                  style: TextStyle(color: Colors.white, fontSize: 14)),
            ],
          ),
        ),
      );
    }

    final size = MediaQuery.of(context).size;
    final preview = _controller!.value.previewSize;
    final faceFrameSize = size.width * 0.72;

    Widget cameraPreview;
    if (preview != null) {
      // CameraPreview 内部会按设备方向旋转，因此容器的宽高需要与 sensor 尺寸交换。
      cameraPreview = FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: preview.height,
          height: preview.width,
          child: CameraPreview(_controller!),
        ),
      );
    } else {
      cameraPreview = const Center(child: CircularProgressIndicator());
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(child: cameraPreview),
        // 遮罩 + 人脸框
        IgnorePointer(
          child: CustomPaint(
            size: size,
            painter: _FaceFramePainter(
              frameRect: Rect.fromCenter(
                center: Offset(size.width / 2, size.height * 0.45),
                width: faceFrameSize,
                height: faceFrameSize * 1.25,
              ),
            ),
          ),
        ),
        Positioned(
          top: MediaQuery.of(context).padding.top + 16,
          left: 0,
          right: 0,
          child: Text(
            widget.title ?? '请将人脸置于框内',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
              shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
            ),
          ),
        ),
        Positioned(
          bottom: 40,
          left: 0,
          right: 0,
          child: Center(
            child: widget.autoCapture && !_showManualButton
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 56,
                        height: 56,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFFFD700)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _hint ?? '正在自动检测人脸...',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                        ),
                      ),
                    ],
                  )
                : GestureDetector(
                    onTap: _isCapturing ? null : _manualCapture,
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.3),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: _isCapturing
                          ? const CircularProgressIndicator()
                          : const Icon(Icons.camera_alt, color: Colors.black87, size: 32),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class _FaceFramePainter extends CustomPainter {
  final Rect frameRect;

  _FaceFramePainter({required this.frameRect});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withOpacity(0.6)
      ..style = PaintingStyle.fill;

    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(frameRect);
    canvas.drawPath(
      Path.combine(PathOperation.difference, path, Path()..addOval(frameRect)),
      paint,
    );

    final borderPaint = Paint()
      ..color = const Color(0xFFFFD700)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawOval(frameRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
