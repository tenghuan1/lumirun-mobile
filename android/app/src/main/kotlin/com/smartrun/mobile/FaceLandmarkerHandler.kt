package com.smartrun.mobile

import android.content.Context
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarker
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/**
 * MediaPipe Tasks FaceLandmarker（IMAGE 运行模式）的 MethodChannel 处理器。
 *
 * 替代 Google ML Kit 人脸检测：ML Kit 依赖 GMS，在 OPPO ColorOS 等机型上检测不出人脸；
 * MediaPipe 为纯本地推理，不依赖 GMS。
 *
 * Dart 侧（face_ml_service.dart）负责把 face_landmarker.task 从 Flutter asset
 * 拷贝到应用支持目录后，将文件路径传过来 createFromOptions。
 */
class FaceLandmarkerHandler(private val context: Context) : MethodChannel.MethodCallHandler {

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var landmarker: FaceLandmarker? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "init" -> {
                val modelPath = call.argument<String>("modelPath")
                if (modelPath.isNullOrEmpty()) {
                    result.error("BAD_ARG", "modelPath 为空", null)
                    return
                }
                executor.execute {
                    try {
                        if (landmarker == null) {
                            val bytes = File(modelPath).readBytes()
                            val buffer = ByteBuffer.allocateDirect(bytes.size)
                            buffer.put(bytes)
                            buffer.rewind()
                            val baseOptions = BaseOptions.builder()
                                .setModelAssetBuffer(buffer)
                                .setDelegate(Delegate.CPU)
                                .build()
                            val options = FaceLandmarker.FaceLandmarkerOptions.builder()
                                .setBaseOptions(baseOptions)
                                .setRunningMode(RunningMode.IMAGE)
                                .setNumFaces(5)
                                .setOutputFaceBlendshapes(true)
                                .build()
                            landmarker = FaceLandmarker.createFromOptions(context, options)
                        }
                        mainHandler.post { result.success(true) }
                    } catch (e: Throwable) {
                        mainHandler.post { result.error("INIT_FAILED", e.message, null) }
                    }
                }
            }
            "detect" -> {
                val imagePath = call.argument<String>("imagePath")
                if (imagePath.isNullOrEmpty()) {
                    result.error("BAD_ARG", "imagePath 为空", null)
                    return
                }
                executor.execute {
                    val lm = landmarker
                    if (lm == null) {
                        mainHandler.post { result.error("NOT_INIT", "FaceLandmarker 未初始化", null) }
                        return@execute
                    }
                    try {
                        val bitmap = BitmapFactory.decodeFile(imagePath)
                        if (bitmap == null) {
                            mainHandler.post { result.error("DECODE_FAILED", "图片解码失败", null) }
                            return@execute
                        }
                        val image = BitmapImageBuilder(bitmap).build()
                        val res = lm.detect(image)
                        // 0.10.14: faceBlendshapes() 返回 Optional<List<List<Category>>>
                        val blendshapes = res.faceBlendshapes().let {
                            if (it.isPresent) it.get() else null
                        }
                        val faces = ArrayList<Map<String, Any>>(res.faceLandmarks().size)
                        res.faceLandmarks().forEachIndexed { i, landmarks ->
                            if (landmarks.isEmpty()) return@forEachIndexed
                            var minX = 1f; var minY = 1f; var maxX = 0f; var maxY = 0f
                            for (l in landmarks) {
                                if (l.x() < minX) minX = l.x()
                                if (l.y() < minY) minY = l.y()
                                if (l.x() > maxX) maxX = l.x()
                                if (l.y() > maxY) maxY = l.y()
                            }
                            // 从 blendshapes 提取双眼闭合程度（1=闭眼）
                            var blinkLeft = -1f
                            var blinkRight = -1f
                            blendshapes?.getOrNull(i)?.forEach { c ->
                                when (c.categoryName()) {
                                    "eyeBlinkLeft" -> blinkLeft = c.score()
                                    "eyeBlinkRight" -> blinkRight = c.score()
                                }
                            }
                            // 头部姿态校验所需的少量关键点（归一化坐标）：
                            // 1=鼻尖 33/396=左右眼外角 152=下巴
                            fun pt(i: Int): List<Float>? =
                                landmarks.getOrNull(i)?.let { listOf(it.x(), it.y()) }
                            val points = mapOf(
                                "noseTip" to pt(1),
                                "leftEyeOuter" to pt(33),
                                "rightEyeOuter" to pt(396),
                                "chin" to pt(152)
                            )
                            faces.add(
                                mapOf(
                                    "bbox" to listOf(
                                        minX * bitmap.width,
                                        minY * bitmap.height,
                                        (maxX - minX) * bitmap.width,
                                        (maxY - minY) * bitmap.height
                                    ),
                                    "eyeBlinkLeft" to blinkLeft,
                                    "eyeBlinkRight" to blinkRight,
                                    "points" to points
                                )
                            )
                        }
                        val out = mapOf(
                            "count" to faces.size,
                            "imageWidth" to bitmap.width,
                            "imageHeight" to bitmap.height,
                            "faces" to faces
                        )
                        bitmap.recycle()
                        mainHandler.post { result.success(out) }
                    } catch (e: Throwable) {
                        mainHandler.post { result.error("DETECT_FAILED", e.message, null) }
                    }
                }
            }
            "close" -> {
                executor.execute {
                    try {
                        landmarker?.close()
                    } catch (_: Throwable) {
                    }
                    landmarker = null
                    mainHandler.post { result.success(true) }
                }
            }
            else -> result.notImplemented()
        }
    }
}
