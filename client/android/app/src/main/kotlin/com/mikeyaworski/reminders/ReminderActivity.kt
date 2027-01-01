package com.mikeyaworski.reminders

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

private const val ASK_NOTIFICATIONS = 1

class ReminderActivity : FlutterActivity() {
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
                        app.forgetCleared()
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
                        app.notify(
                            call.argument("id")!!, call.argument("title")!!, call.argument("body")!!,
                            sensitive = call.argument("sensitive")!!, silent = call.argument("silent")!!,
                        )
                        result.success(null)
                    }
                    "clearRead" -> {
                        app.clearRead(call.argument<List<Int>>("keep")!!.toSet(), call.argument("through")!!)
                        result.success(null)
                    }
                    "hideText" -> {
                        app.hideText = call.arguments()!!
                        result.success(null)
                    }
                    "notificationSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
                        )
                        result.success(null)
                    }
                    "openLink" -> {
                        val link = Uri.parse(call.arguments()!!)
                        result.success(
                            link.scheme in listOf("http", "https") && runCatching {
                                startActivity(Intent(Intent.ACTION_VIEW, link))
                            }.isSuccess,
                        )
                    }
                    "showIcon" -> {
                        LauncherIcon.color = call.arguments()
                        app.store.edit().putString("accent", LauncherIcon.color).apply()
                        result.success(null)
                    }
                    "install" -> Installer.install(this, File(call.arguments<String>()!!), result)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onStop() {
        super.onStop()
        // Some phones close the app when its icon changes, so not while it is
        // being used.
        if (!isChangingConfigurations) LauncherIcon.apply(this)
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
