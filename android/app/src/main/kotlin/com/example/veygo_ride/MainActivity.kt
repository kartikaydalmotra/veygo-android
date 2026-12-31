
package com.example.veygo_ride

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {

        private const val AVAILABILITY_CHANNEL =
            "com.veygo.ride/driver_availability"
    }

    override fun configureFlutterEngine(
        flutterEngine: FlutterEngine
    ) {

        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AVAILABILITY_CHANNEL
        ).setMethodCallHandler { call, result ->

            when (call.method) {

                "startAvailabilityService" -> {

                    val baseUrl =
                        call.argument<String>("base_url")
                            ?.trimEnd('/') ?: ""

                    val accessToken =
                        call.argument<String>("access_token")
                            ?: ""

                    val sessionId =
                        call.argument<String>("session_id")
                            ?: ""

                    if (
                        baseUrl.isBlank() ||
                        !accessToken.matches(
                            Regex("[a-fA-F0-9]{64}")
                        ) ||
                        !sessionId.matches(
                            Regex("[a-f0-9]{64}")
                        )
                    ) {

                        result.error(
                            "INVALID_ARGUMENTS",
                            "Invalid availability session parameters.",
                            null
                        )

                        return@setMethodCallHandler
                    }

                    try {

                        val intent = Intent(
                            this,
                            DriverAvailabilityService::class.java
                        ).apply {

                            action =
                                DriverAvailabilityService.ACTION_START

                            putExtra(
                                DriverAvailabilityService.EXTRA_BASE_URL,
                                baseUrl
                            )

                            putExtra(
                                DriverAvailabilityService.EXTRA_ACCESS_TOKEN,
                                accessToken
                            )

                            putExtra(
                                DriverAvailabilityService.EXTRA_SESSION_ID,
                                sessionId
                            )
                        }

                        if (Build.VERSION.SDK_INT >= 26) {

                            startForegroundService(intent)

                        } else {

                            startService(intent)
                        }

                        result.success(
                            mapOf(
                                "success" to true,
                                "start_requested" to true
                            )
                        )

                    } catch (_: Exception) {

                        result.error(
                            "SERVICE_START_FAILED",
                            "Unable to start driver availability service.",
                            null
                        )
                    }
                }

                "stopAvailabilityService" -> {

                    try {

                        val intent = Intent(
                            this,
                            DriverAvailabilityService::class.java
                        )

                        stopService(intent)

                        result.success(
                            mapOf(
                                "success" to true,
                                "stop_requested" to true
                            )
                        )

                    } catch (_: Exception) {

                        result.error(
                            "SERVICE_STOP_FAILED",
                            "Unable to stop driver availability service.",
                            null
                        )
                    }
                }

                "hasConfirmedHeartbeat" -> {
                    result.success(DriverAvailabilityService.hasConfirmedHeartbeat(
                        call.argument<String>("session_id") ?: ""
                    ))
                }

                "isAvailabilityServiceRunning" -> {

                    result.success(
                        DriverAvailabilityService.isRunning
                    )
                }

                "isAvailabilityServiceSupported" -> {

                    result.success(
                        Build.VERSION.SDK_INT >= 26
                    )
                }

                else -> {

                    result.notImplemented()
                }
            }
        }
    }
}
