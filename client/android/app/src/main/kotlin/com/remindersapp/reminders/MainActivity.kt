package com.remindersapp.reminders

import android.Manifest
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.os.Build
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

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
                    "derive" -> inBackground(result) {
                        Crypto.derive(call.argument("username")!!, call.argument("password")!!)
                    }
                    "newWrappedKey" -> inBackground(result) { Crypto.wrap(call.arguments()!!, Crypto.newKey()) }
                    "rewrap" -> inBackground(result) {
                        val key = Crypto.unwrap(call.argument("oldKey")!!, call.argument("wrapped")!!)
                        Crypto.wrap(call.argument("newKey")!!, key!!)
                    }
                    "unlock" -> inBackground(result) {
                        app.messageKey = Crypto.unwrap(call.argument("wrapKey")!!, call.argument("wrapped")!!)!!
                    }
                    "forget" -> {
                        app.messageKey = null
                        result.success(null)
                    }
                    "hasKey" -> result.success(app.messageKey != null)
                    "seal" -> inBackground(result) { Crypto.seal(app.messageKey!!, call.arguments()!!) }
                    "open" -> inBackground(result) {
                        val key = app.messageKey
                        call.arguments<List<String>>()!!.map { sealed -> key?.let { Crypto.open(it, sealed) } }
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

    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        thread {
            val outcome = runCatching(work)
            runOnUiThread {
                outcome.fold(
                    { result.success(if (it == Unit) null else it) },
                    { result.error("crypto", it.toString(), null) },
                )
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
