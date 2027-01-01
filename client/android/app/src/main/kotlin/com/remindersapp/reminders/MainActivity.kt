package com.remindersapp.reminders

import android.Manifest
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.os.Build
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val ASK_NOTIFICATIONS = 1

class MainActivity : FlutterActivity() {
    private val app get() = application as App
    private var asked: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reminders/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "load" -> result.success(app.store.getString("store", null))
                    "save" -> {
                        app.store.edit().putString("store", call.arguments()).apply()
                        result.success(null)
                    }
                    "askPermission" -> askPermission(result)
                    "pushToken" -> getPushToken(call.arguments()!!, result)
                    "notify" -> {
                        app.notify(call.argument("id")!!, call.argument("title")!!, call.argument("body")!!)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun notificationsAllowed() =
        getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    private fun askPermission(result: MethodChannel.Result) {
        val canAsk = Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        if (!canAsk || asked != null) {
            result.success(notificationsAllowed())
            return
        }
        asked = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), ASK_NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code != ASK_NOTIFICATIONS) return
        asked?.success(notificationsAllowed())
        asked = null
    }

    private fun getPushToken(options: Map<String, String>, result: MethodChannel.Result) {
        try {
            app.useFirebase(options)
            FirebaseMessaging.getInstance().token.addOnCompleteListener {
                if (it.isSuccessful) result.success(it.result)
                else result.error("push", it.exception?.message ?: "unknown error", null)
            }
        } catch (e: Exception) {
            result.error("push", e.message ?: e.toString(), null)
        }
    }
}
