package com.smartrun.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.SystemClock
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat

/**
 * 跑步定位前台服务。
 *
 * 在跑步过程中保持前台通知，使应用进程在锁屏、切换应用等场景下不被系统轻易回收，
 * 从而保证 Dart 层定位流持续采集轨迹点。
 *
 * 关键修复：显式调用 LocationManager.requestLocationUpdates(GPS_PROVIDER + NETWORK_PROVIDER)
 * 强制拉起系统 GPS 定位通道。geolocator 在部分品牌机（OPPO/ColorOS 等）
 * forceAndroidLocationManager=true 时疑似只请求了 NETWORK_PROVIDER，导致精度永远只有 50-200m
 * （基站/WiFi 定位），GPS 卫星永远不搜。本服务的热启动确保 GPS_PROVIDER 被同时请求。
 * geolocator 自身已经在监听同一个 LocationManager 的流，所以 GPS emit 出来的高精度位置
 * 会自动被 geolocator 捕获并回调给 Flutter 层，无需额外的 MethodChannel 桥接。
 */
class ForegroundService : Service(), LocationListener {

    companion object {
        private const val CHANNEL_ID = "smartrun_run_channel"
        private const val CHANNEL_NAME = "跑步定位服务"
        private const val NOTIFICATION_ID = 1001

        /** 人脸核验提醒使用独立的高优先级通道，确保锁屏时也能响铃并震动。 */
        private const val ALERT_CHANNEL_ID = "smartrun_face_alert_channel"
        private const val ALERT_CHANNEL_NAME = "人脸核验提醒"
        private const val ALERT_NOTIFICATION_ID = 1002

        private const val ACTION_START = "com.smartrun.mobile.action.START_RUN"
        private const val ACTION_STOP = "com.smartrun.mobile.action.STOP_RUN"
        private const val ACTION_UPDATE = "com.smartrun.mobile.action.UPDATE_RUN"
        private const val ACTION_ALERT = "com.smartrun.mobile.action.FACE_ALERT"

        private const val EXTRA_DISTANCE = "distance"
        private const val EXTRA_DURATION = "duration"
        private const val EXTRA_STATUS = "status"
        private const val EXTRA_ACTIVE = "active"

        fun createStartIntent(context: Context): Intent {
            return Intent(context, ForegroundService::class.java).apply {
                action = ACTION_START
            }
        }

        fun createStopIntent(context: Context): Intent {
            return Intent(context, ForegroundService::class.java).apply {
                action = ACTION_STOP
            }
        }

        fun createAlertIntent(context: Context, active: Boolean): Intent {
            return Intent(context, ForegroundService::class.java).apply {
                action = ACTION_ALERT
                putExtra(EXTRA_ACTIVE, active)
            }
        }
    }

    private lateinit var locationManager: LocationManager
    private var locationWarmedUp = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        locationManager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                showForegroundNotification()
                warmUpLocationProviders()
            }
            ACTION_STOP -> {
                hideForegroundNotification()
            }
            ACTION_UPDATE -> {
                val distance = intent.getDoubleExtra(EXTRA_DISTANCE, 0.0)
                val duration = intent.getIntExtra(EXTRA_DURATION, 0)
                val status = intent.getStringExtra(EXTRA_STATUS)
                updateNotification(distance, duration, status)
            }
            ACTION_ALERT -> {
                val active = intent.getBooleanExtra(EXTRA_ACTIVE, false)
                if (active) {
                    showFaceAlert()
                } else {
                    hideFaceAlert()
                }
            }
        }
        return START_STICKY
    }

    /**
     * 显式请求 GPS_PROVIDER + NETWORK_PROVIDER，确保系统 GPS 被拉起。
     * geolocator 在部分品牌机 forceAndroidLocationManager=true 时疑似只走了 NETWORK_PROVIDER，
     * 导致永远只有基站/WiFi 粗定位（精度 50-200m）。这里强制 GPS provider 热启动，
     * geolocator 自身在监听同一个 LocationManager，所以 GPS emit 的高精度位置
     * 会自动透传给 Flutter 层。
     *
     * 同时 requestSingleUpdate 立即获取一次缓存位置，缩短冷启动等待。
     */
    private fun warmUpLocationProviders() {
        if (locationWarmedUp) return
        locationWarmedUp = true
        try {
            // GPS provider：高精度，冷启动 30-60s 后精度掉到 5-15m
            if (locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                locationManager.requestLocationUpdates(
                    LocationManager.GPS_PROVIDER,
                    0L, 0f, this@ForegroundService
                )
            }
            // 网络 provider：基站/WiFi，瞬间返回，精度 50-200m 兜底
            if (locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                locationManager.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    0L, 0f, this@ForegroundService
                )
            }
        } catch (e: SecurityException) {
            // 缺少定位权限，放弃热启动；geolocator 自己也会因权限报错
        } catch (_: Exception) {
            // 某些机型 isProviderEnabled=false 时 requestLocationUpdates 会抛异常
        }
    }

    private fun showForegroundNotification() {
        val notification = buildNotification(distanceKm = 0.0, durationSeconds = 0)
        startForeground(NOTIFICATION_ID, notification)
    }

    private fun hideForegroundNotification() {
        // 清理 LocationManager 监听
        try {
            locationManager.removeUpdates(this@ForegroundService)
        } catch (_: Exception) {}
        locationWarmedUp = false
        hideFaceAlert()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    // LocationListener 空实现——我们不自己消费位置，让 geolocator 的回调自然透传
    override fun onLocationChanged(location: Location) {}
    override fun onProviderEnabled(provider: String) {}
    override fun onProviderDisabled(provider: String) {}
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

    /**
     * 更新通知内容，供 Flutter 端调用以展示实时里程与时长。
     */
    fun updateNotification(distanceKm: Double, durationSeconds: Int, statusLine: String? = null) {
        val notification = buildNotification(distanceKm, durationSeconds, statusLine)
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(NOTIFICATION_ID, notification)
    }

    /**
     * 显示「需要人脸核验」高优先级提醒。
     *
     * 锁屏且 App 处于后台时，FlutterTts 的语音播报可能被系统限制或用户听不到，
     * 这里用独立的高优先级通道 + 震动 + 锁屏可见的通知兜底，点击可直接回到核验界面。
     */
    private fun showFaceAlert() {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(MainActivity.EXTRA_FACE_CHECK, true)
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            1,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(this, ALERT_CHANNEL_ID)
            .setContentTitle("需要人脸核验")
            .setContentText("请点击打开逐光完成核验，超时未响应本次成绩将转人工复核")
            .setSmallIcon(R.drawable.ic_notification)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(false)
            .setAutoCancel(false)
            .setContentIntent(pendingIntent)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .build()

        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(ALERT_NOTIFICATION_ID, notification)

        // 部分 ROM 会忽略通道震动设置，额外触发一次系统震动确保能感知
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as android.os.VibratorManager).defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator
            }
            if (vibrator.hasVibrator()) {
                vibrator.vibrate(longArrayOf(0, 400, 200, 400), -1)
            }
        } catch (_: Exception) {
        }
    }

    private fun hideFaceAlert() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(ALERT_NOTIFICATION_ID)
    }

    private fun buildNotification(
        distanceKm: Double,
        durationSeconds: Int,
        statusLine: String? = null
    ): Notification {
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            packageManager.getLaunchIntentForPackage(packageName)?.apply {
                flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val hours = durationSeconds / 3600
        val minutes = (durationSeconds % 3600) / 60
        val seconds = durationSeconds % 60
        val durationText = String.format("%02d:%02d:%02d", hours, minutes, seconds)

        val text = if (statusLine.isNullOrEmpty()) {
            "里程 ${String.format("%.2f", distanceKm)} km · 时长 $durationText"
        } else {
            "$statusLine · 里程 ${String.format("%.2f", distanceKm)} km · 时长 $durationText"
        }

        // 锁屏卡片：里程由 Dart 侧每 5 秒刷新，计时交给系统 Chronometer 自动走秒，
        // 这样锁屏后不用频繁唤醒通知更新，时间也不会像静态文本那样停住。
        val base = SystemClock.elapsedRealtime() - durationSeconds * 1000L
        val description = if (statusLine.isNullOrEmpty()) {
            "正在跑步"
        } else {
            "正在跑步 · $statusLine"
        }
        val distanceText = String.format("%.2f 公里", distanceKm)

        fun buildViews(): RemoteViews {
            val v = RemoteViews(packageName, R.layout.notification_run)
            v.setTextViewText(R.id.notif_distance, distanceText)
            v.setTextViewText(R.id.notif_title, description)
            v.setChronometer(R.id.notif_chronometer, base, null, true)
            return v
        }

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("正在跑步")
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_notification)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setShowWhen(false)
            .setContentIntent(contentIntent)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCustomContentView(buildViews())
            .setCustomBigContentView(buildViews())
        // Android 12 起前台服务通知默认延后约 10 秒展示，立即模式让锁屏能马上看到
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(
                NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE
            )
        }
        return builder.build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "跑步过程中持续定位并记录轨迹"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)

            val alertChannel = NotificationChannel(
                ALERT_CHANNEL_ID,
                ALERT_CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "跑步中需要人脸核验时提醒，确保锁屏状态也能感知"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 400, 200, 400)
                setShowBadge(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            manager.createNotificationChannel(alertChannel)
        }
    }
}
