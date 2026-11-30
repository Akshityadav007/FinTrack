package com.fintrack.app

import android.content.Intent
import android.content.pm.PackageManager
import android.Manifest
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var pendingSmsPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "notificationAccessEnabled" -> result.success(TransactionNotificationListener.isEnabled(this))
                "openNotificationSettings" -> {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    result.success(null)
                }
                "openAppPermissions" -> {
                    val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                        data = android.net.Uri.fromParts("package", packageName, null)
                    }
                    startActivity(intent)
                    result.success(null)
                }
                "getNotificationSources" -> result.success(TransactionNotificationListener.sources(this))
                "getMonitoredPackages" -> result.success(TransactionNotificationListener.monitored(this))
                "setMonitoredPackages" -> {
                    val packages = call.argument<List<String>>("packages") ?: emptyList()
                    TransactionNotificationListener.setMonitored(this, packages)
                    result.success(null)
                }
                "drainNotificationEvents" -> result.success(TransactionNotificationListener.drain(this))
                "acknowledgeNotificationEvents" -> {
                    val ids = call.argument<List<String>>("ids") ?: emptyList()
                    TransactionNotificationListener.acknowledge(this, ids)
                    result.success(null)
                }
                "smsPermissionGranted" -> result.success(checkSelfPermission(Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED)
                "smsTrackingEnabled" -> result.success(getSharedPreferences("fintrack_sms_state", MODE_PRIVATE).getBoolean("tracking_enabled", false))
                "setSmsTrackingEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") == true
                    if (enabled && checkSelfPermission(Manifest.permission.RECEIVE_SMS) != PackageManager.PERMISSION_GRANTED) {
                        result.error("permission_denied", "SMS permission is required to enable tracking.", null)
                    } else {
                        getSharedPreferences("fintrack_sms_state", MODE_PRIVATE).edit().putBoolean("tracking_enabled", enabled).apply()
                        if (!enabled) SmsQueue.clear(this)
                        result.success(null)
                    }
                }
                "requestSmsPermission" -> {
                    if (checkSelfPermission(Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED) {
                        getSharedPreferences("fintrack_sms_state", MODE_PRIVATE).edit().putBoolean("tracking_enabled", true).apply()
                        result.success(true)
                    } else {
                        pendingSmsPermission = result
                        requestPermissions(arrayOf(Manifest.permission.RECEIVE_SMS), SMS_PERMISSION_REQUEST)
                    }
                }
                "drainSmsEvents" -> result.success(SmsQueue.drain(this))
                "acknowledgeSmsEvents" -> {
                    val ids = call.argument<List<String>>("ids") ?: emptyList()
                    SmsQueue.acknowledge(this, ids)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Android API")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SMS_PERMISSION_REQUEST) {
            pendingSmsPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingSmsPermission = null
        }
    }

    companion object {
        private const val CHANNEL = "fintrack/notifications"
        private const val SMS_PERMISSION_REQUEST = 9041
    }
}
