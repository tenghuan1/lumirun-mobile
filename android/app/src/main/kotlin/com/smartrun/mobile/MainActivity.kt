package com.smartrun.mobile

import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.smartrun.mobile/foreground"
        private const val FACE_LANDMARKER_CHANNEL = "com.smartrun.mobile/face_landmarker"
        private const val UPDATE_CHANNEL = "com.smartrun.mobile/update"

        /** 点击「需要人脸核验」通知时携带的标记。 */
        const val EXTRA_FACE_CHECK = "face_check"
    }

    private val faceLandmarkerHandler by lazy { FaceLandmarkerHandler(applicationContext) }
    private var foregroundChannel: MethodChannel? = null
    /** 冷启动时 Flutter 尚未注册回调，先把点击事件暂存，等 Dart 侧主动取走。 */
    private var pendingFaceCheck = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_FACE_CHECK, false) != true) return
        intent.removeExtra(EXTRA_FACE_CHECK)
        pendingFaceCheck = true
        // 应用已在运行时直接通知 Flutter 触发核验
        foregroundChannel?.invokeMethod("onFaceCheckRequest", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FACE_LANDMARKER_CHANNEL)
            .setMethodCallHandler(faceLandmarkerHandler)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        foregroundChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startRun" -> {
                    startRunService()
                    result.success(true)
                }
                "stopRun" -> {
                    stopRunService()
                    result.success(true)
                }
                "updateNotification" -> {
                    val distance = call.argument<Double>("distance") ?: 0.0
                    val duration = call.argument<Int>("duration") ?: 0
                    val status = call.argument<String>("status")
                    updateRunNotification(distance, duration, status)
                    result.success(true)
                }
                "setFaceCheckAlert" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    setFaceCheckAlert(active)
                    result.success(true)
                }
                "consumeFaceCheckRequest" -> {
                    val pending = pendingFaceCheck
                    pendingFaceCheck = false
                    result.success(pending)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("INVALID_PATH", "APK 路径为空", null)
                        } else {
                            try {
                                installApk(File(path))
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("INSTALL_FAILED", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun installApk(file: File) {
        if (!file.exists()) {
            throw IllegalArgumentException("APK 文件不存在: ${file.path}")
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    private fun startRunService() {
        val intent = ForegroundService.createStartIntent(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun stopRunService() {
        val intent = ForegroundService.createStopIntent(this)
        stopService(intent)
    }

    private fun updateRunNotification(distance: Double, duration: Int, status: String?) {
        // 通过发送广播方式更新通知内容，避免绑定服务
        val intent = Intent(this, ForegroundService::class.java).apply {
            action = "com.smartrun.mobile.action.UPDATE_RUN"
            putExtra("distance", distance)
            putExtra("duration", duration)
            putExtra("status", status)
        }
        startService(intent)
    }

    /** 显示/清除「需要人脸核验」高优先级提醒。 */
    private fun setFaceCheckAlert(active: Boolean) {
        val intent = ForegroundService.createAlertIntent(this, active)
        startService(intent)
    }
}
