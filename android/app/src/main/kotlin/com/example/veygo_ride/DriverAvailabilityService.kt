
package com.example.veygo_ride

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class DriverAvailabilityService : Service() {

    companion object {
        const val ACTION_START =
            "com.veygo.availability.START"

        const val ACTION_STOP =
            "com.veygo.availability.STOP"

        const val EXTRA_BASE_URL = "base_url"
        const val EXTRA_ACCESS_TOKEN = "access_token"
        const val EXTRA_SESSION_ID = "session_id"

        private const val CHANNEL_ID =
            "veygo_driver_availability"

        private const val NOTIFICATION_ID = 8201

        private const val HEARTBEAT_INTERVAL = 10L
        private const val TIMEOUT_MS = 30000L

        @Volatile
        var isRunning = false
            private set

        @Volatile private var confirmedSession = ""
        @Volatile private var confirmedAt = 0L

        fun hasConfirmedHeartbeat(id: String): Boolean =
            isRunning && id.isNotEmpty() && confirmedSession == id &&
                confirmedAt > 0L &&
                SystemClock.elapsedRealtime() - confirmedAt < TIMEOUT_MS
    }

    private val executor =
        Executors.newSingleThreadScheduledExecutor()

    @Volatile
    private var stopped = false

    @Volatile
    private var connection: HttpURLConnection? = null

    private var baseUrl = ""
    private var accessToken = ""
    private var sessionId = ""

    private var lastSuccess = 0L
    private var started = false

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onBind(intent: Intent?): IBinder? {
        return null
    }

    override fun onStartCommand(
        intent: Intent?,
        flags: Int,
        startId: Int
    ): Int {

        if (intent?.action == ACTION_STOP) {
            stopAvailability()
            return START_NOT_STICKY
        }

        if (intent?.action != ACTION_START) {
            stopAvailability()
            return START_NOT_STICKY
        }

        val newBaseUrl =
            intent.getStringExtra(EXTRA_BASE_URL)
                ?.trimEnd('/') ?: ""

        val newToken =
            intent.getStringExtra(EXTRA_ACCESS_TOKEN)
                ?: ""

        val newSession =
            intent.getStringExtra(EXTRA_SESSION_ID)
                ?: ""

        if (
            newBaseUrl.isBlank() ||
            !newToken.matches(Regex("[a-fA-F0-9]{64}")) ||
            !newSession.matches(Regex("[a-f0-9]{64}"))
        ) {
            stopAvailability()
            return START_NOT_STICKY
        }

        val validUrl = try {
            val url = URL(newBaseUrl)

            url.protocol == "https" ||
                (
                    BuildConfig.DEBUG &&
                    url.protocol == "http" &&
                    url.host in listOf(
                        "10.0.2.2",
                        "localhost",
                        "127.0.0.1"
                    )
                )
        } catch (_: Exception) {
            false
        }

        if (!validUrl) {
            stopAvailability()
            return START_NOT_STICKY
        }

        if (started) {
            if (
                sessionId != newSession ||
                accessToken != newToken ||
                baseUrl != newBaseUrl
            ) {
                stopAvailability()
            }

            return START_NOT_STICKY
        }

        baseUrl = newBaseUrl
        accessToken = newToken
        sessionId = newSession

        stopped = false
        lastSuccess = SystemClock.elapsedRealtime()

        try {
            val notification = buildNotification()

            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(
                    NOTIFICATION_ID,
                    notification
                )
            }
        } catch (_: Exception) {
            stopAvailability()
            return START_NOT_STICKY
        }

        confirmedSession = ""
        confirmedAt = 0L
        started = true
        isRunning = true

        executor.scheduleAtFixedRate(
            {
                if (!stopped) {
                    sendHeartbeat()
                }
            },
            0L,
            HEARTBEAT_INTERVAL,
            TimeUnit.SECONDS
        )

        return START_NOT_STICKY
    }

    private fun sendHeartbeat() {

        if (stopped) return

        if (
            SystemClock.elapsedRealtime() -
            lastSuccess >= TIMEOUT_MS
        ) {
            stopAvailability()
            return
        }

        var http: HttpURLConnection? = null

        try {
            val endpoint =
                "$baseUrl/veygo/v1/driver-session/heartbeat"

            http = URL(endpoint)
                .openConnection() as HttpURLConnection

            connection = http

            if (stopped) return

            http.requestMethod = "POST"
            http.connectTimeout = 5000
            http.readTimeout = 5000
            http.instanceFollowRedirects = false
            http.useCaches = false
            http.doOutput = true

            http.setRequestProperty(
                "Authorization",
                "Bearer $accessToken"
            )

            http.setRequestProperty(
                "Content-Type",
                "application/json"
            )

            http.setRequestProperty(
                "Accept",
                "application/json"
            )

            val payload = JSONObject().apply {
                put("session_id", sessionId)
            }.toString()

            http.outputStream.use {
                it.write(payload.toByteArray(Charsets.UTF_8))
            }

            val status = http.responseCode

            if (stopped) return

            when (status) {

                200 -> {
                    val body = http.inputStream
                        .bufferedReader()
                        .use { it.readText() }

                    val result = JSONObject(body)

                    val valid =
                        result.optBoolean("success", false) &&
                        result.optBoolean("online", false) &&
                        result.optString("session_id") == sessionId

                    if (!valid) {
                        stopAvailability()
                        return
                    }

                    synchronized(this) {
                        if (stopped) return
                        lastSuccess = SystemClock.elapsedRealtime()
                        confirmedAt = lastSuccess
                        confirmedSession = sessionId
                    }
                }

                400, 401, 403, 404, 409, 410 -> {
                    stopAvailability()
                    return
                }

                else -> {
                    checkTimeout()
                }
            }

        } catch (_: Exception) {

            if (!stopped) {
                checkTimeout()
            }

        } finally {

            http?.disconnect()
            connection = null
        }
    }

    private fun checkTimeout() {
        if (
            SystemClock.elapsedRealtime() -
            lastSuccess >= TIMEOUT_MS
        ) {
            stopAvailability()
        }
    }

    private fun createNotificationChannel() {

        if (Build.VERSION.SDK_INT >= 26) {

            val channel = NotificationChannel(
                CHANNEL_ID,
                "Driver availability",
                NotificationManager.IMPORTANCE_LOW
            ).apply {

                description =
                    "Keeps Veygo driver availability active."

                enableVibration(false)
                setSound(null, null)
                setShowBadge(false)
            }

            getSystemService(
                NotificationManager::class.java
            ).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification {

        val openIntent = Intent(
            this,
            MainActivity::class.java
        ).apply {
            flags =
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }

        val pendingIntent = PendingIntent.getActivity(
            this,
            8201,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )

        val builder =
            if (Build.VERSION.SDK_INT >= 26) {
                Notification.Builder(this, CHANNEL_ID)
            } else {
                Notification.Builder(this)
            }

        builder
            .setContentTitle("Veygo Ride • Online")
            .setContentText("You are available for ride requests.")
            .setSmallIcon(R.drawable.ic_veygo_notification)
            .setColor(Color.parseColor("#02CA51"))
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PRIVATE)

        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(
                Notification.FOREGROUND_SERVICE_IMMEDIATE
            )
        }

        return builder.build()
    }

    @Synchronized
    private fun stopAvailability() {

        if (stopped) return

        stopped = true
        isRunning = false
        confirmedSession = ""
        confirmedAt = 0L

        connection?.disconnect()

        executor.shutdownNow()

        accessToken = ""
        sessionId = ""
        baseUrl = ""

        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }

        stopSelf()
    }

    override fun onDestroy() {

        stopped = true
        isRunning = false
        confirmedSession = ""
        confirmedAt = 0L

        connection?.disconnect()
        executor.shutdownNow()

        accessToken = ""
        sessionId = ""
        baseUrl = ""

        super.onDestroy()
    }
}
