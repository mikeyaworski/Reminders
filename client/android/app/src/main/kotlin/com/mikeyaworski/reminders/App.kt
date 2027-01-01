package com.mikeyaworski.reminders

import android.app.Application
import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.app.Notification
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions

private const val CHANNEL = "reminders"
const val HIDDEN_TEXT = "Open the app to read it."
private val FIREBASE_KEYS = listOf("projectId", "senderId", "appId", "apiKey")

/** Also runs when a push notification starts the app in the background. */
class App : Application() {
    val store by lazy { getSharedPreferences("reminders", Context.MODE_PRIVATE)!! }

    /** The key of the messages, once logged in. */
    var messageKey: String?
        get() = store.getString("messageKey", null)
        set(key) = store.edit().putString("messageKey", key).apply()

    /** Whether the lock screen shows notifications without their text. */
    var hideText: Boolean
        get() = store.getBoolean("hideText", false)
        set(on) {
            store.edit().putBoolean("hideText", on).apply()
            updateShown(hide = on && isLocked())
        }

    private class Content(val title: String, val body: String, val time: Long)

    /** What the notifications say, to hide and show it again. Only known while the app runs. */
    private val shown = mutableMapOf<Int, Content>()

    override fun onCreate() {
        super.onCreate()
        val channel = NotificationChannel(CHANNEL, "Reminders", NotificationManager.IMPORTANCE_HIGH)
        channel.enableVibration(true)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)

        // Android only hides text itself if its own settings say so.
        registerReceiver(
            object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    if (!hideText) return
                    updateShown(
                        hide = when (intent.action) {
                            Intent.ACTION_SCREEN_OFF -> true
                            Intent.ACTION_USER_PRESENT -> false
                            else -> isLocked()
                        },
                    )
                }
            },
            IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_USER_PRESENT)
            },
        )

        val saved = FIREBASE_KEYS.associateWith { store.getString(it, null) ?: return }
        startFirebase(saved)
    }

    /** Uses the project that the server named, rather than one built into the app. */
    fun useFirebase(options: Map<String, String>) {
        val changed = FIREBASE_KEYS.any { store.getString(it, null) != options[it] }
        if (!changed && FirebaseApp.getApps(this).isNotEmpty()) return
        store.edit().apply { FIREBASE_KEYS.forEach { putString(it, options.getValue(it)) } }.apply()
        FirebaseApp.getApps(this).forEach { it.delete() }
        startFirebase(options)
    }

    private fun startFirebase(options: Map<String, String>) {
        FirebaseApp.initializeApp(
            this,
            FirebaseOptions.Builder()
                .setProjectId(options.getValue("projectId"))
                .setGcmSenderId(options.getValue("senderId"))
                .setApplicationId(options.getValue("appId"))
                .setApiKey(options.getValue("apiKey"))
                .build(),
        )
    }

    /** As in lib/ui/theme.dart. */
    private fun accentColor() = when (store.getString("accent", null)) {
        "purple" -> 0xFF8F63F4
        "green" -> 0xFF1ED760
        "red" -> 0xFFF0434E
        else -> 0xFF3B8CFF
    }.toInt()

    private fun isLocked() = getSystemService(KeyguardManager::class.java).isKeyguardLocked

    /** Called from the main thread, and from Firebase's. */
    @Synchronized
    fun notify(id: Int, title: String, body: String, time: Long = System.currentTimeMillis()) {
        val content = Content(title, body, time)
        shown[id] = content
        post(id, content, hide = hideText && isLocked(), again = false)
    }

    @Synchronized
    private fun updateShown(hide: Boolean) {
        val active = getSystemService(NotificationManager::class.java).activeNotifications.map { it.id }
        shown.keys.retainAll(active.toSet())
        shown.forEach { (id, content) -> post(id, content, hide, again = true) }
    }

    private fun post(id: Int, content: Content, hide: Boolean, again: Boolean) {
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, ReminderActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE,
        )
        fun build(text: String) = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_bell)
            .setColor(accentColor())
            .setContentTitle(content.title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setWhen(content.time)
            .setShowWhen(true)
            .setAutoCancel(true)
            .setOnlyAlertOnce(again)
            .setContentIntent(open)

        val notification = build(if (hide) HIDDEN_TEXT else content.body)
        if (hideText) {
            notification.setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(build(HIDDEN_TEXT).build())
        }
        getSystemService(NotificationManager::class.java).notify(id, notification.build())
    }
}
