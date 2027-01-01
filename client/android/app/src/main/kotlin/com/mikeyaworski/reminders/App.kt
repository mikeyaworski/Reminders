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
private const val SILENT_CHANNEL = "silent"
const val HIDDEN_TEXT = "Open the app to read it."
private const val CLEARED = "cleared"
private val FIREBASE_KEYS = listOf("projectId", "senderId", "appId", "apiKey")

/** Also runs when a push notification starts the app in the background. */
class App : Application() {
    val store by lazy { getSharedPreferences("reminders", Context.MODE_PRIVATE)!! }

    /** The key of the messages, once logged in. */
    var messageKey: String?
        get() = store.getString("messageKey", null)
        set(key) = store.edit().putString("messageKey", key).apply()

    /** Whether the lock screen shows all notifications without their text, not only sensitive ones. */
    var hideText: Boolean
        get() = store.getBoolean("hideText", false)
        set(on) {
            store.edit().putBoolean("hideText", on).apply()
            updateShown(isLocked()) { true }
        }

    private class Content(
        val title: String,
        val body: String,
        val time: Long,
        val sensitive: Boolean,
        val silent: Boolean,
        val pushed: Boolean,
    )

    /** What the notifications say, to hide and show it again. Only known while the app runs. */
    private val shown = mutableMapOf<Int, Content>()

    override fun onCreate() {
        super.onCreate()
        val channel = NotificationChannel(CHANNEL, "Reminders", NotificationManager.IMPORTANCE_HIGH)
        channel.enableVibration(true)
        // Android only shows the icon and the entry in the list for a low importance.
        val silent = NotificationChannel(SILENT_CHANNEL, "Silent reminders", NotificationManager.IMPORTANCE_LOW)
        getSystemService(NotificationManager::class.java).createNotificationChannels(listOf(channel, silent))

        // Android only hides text itself if its own settings say so.
        registerReceiver(
            object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    val locked = when (intent.action) {
                        Intent.ACTION_SCREEN_OFF -> true
                        Intent.ACTION_USER_PRESENT -> false
                        else -> isLocked()
                    }
                    updateShown(locked) { hideText || it.sensitive }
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
    fun notify(
        id: Int,
        title: String,
        body: String,
        time: Long = System.currentTimeMillis(),
        sensitive: Boolean,
        silent: Boolean,
        pushed: Boolean = false,
    ) {
        val content = Content(title, body, time, sensitive, silent, pushed)
        shown[id] = content
        post(id, content, isLocked(), again = false)
    }

    /** Takes away the notifications up to [through], apart from the ones in [keep]. */
    @Synchronized
    fun clearRead(keep: Set<Int>, through: Int) {
        val manager = getSystemService(NotificationManager::class.java)
        // 0 is the test.
        manager.activeNotifications.map { it.id }.filter { it in 1..through && it !in keep }.forEach {
            manager.cancel(it)
            shown.remove(it)
        }
    }

    /** Takes away what was read on another device, also if its own push only comes later. */
    @Synchronized
    fun clearPushed(ids: List<Int>) {
        val manager = getSystemService(NotificationManager::class.java)
        ids.forEach {
            manager.cancel(it)
            shown.remove(it)
        }
        val all = (cleared() + ids.map { "$it" }).distinct().takeLast(300)
        store.edit().putString(CLEARED, all.joinToString(",")).apply()
    }

    fun wasCleared(id: Int) = "$id" in cleared()

    /** Another server counts from the start again. */
    fun forgetCleared() = store.edit().remove(CLEARED).apply()

    private fun cleared() = store.getString(CLEARED, null)?.split(",") ?: emptyList()

    @Synchronized
    private fun updateShown(locked: Boolean, which: (Content) -> Boolean) {
        val active = getSystemService(NotificationManager::class.java).activeNotifications.map { it.id }
        shown.keys.retainAll(active.toSet())
        shown.forEach { (id, content) -> if (which(content)) post(id, content, locked, again = true) }
    }

    private fun post(id: Int, content: Content, locked: Boolean, again: Boolean) {
        val hide = locked && (hideText || content.sensitive)
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, ReminderActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE,
        )
        fun build(text: String) = Notification.Builder(this, if (content.silent) SILENT_CHANNEL else CHANNEL)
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
        if (content.sensitive && !hide) {
            // If Android pauses the app, it can't take the text out once the screen
            // is locked. The lock screen then leaves out the whole notification.
            notification.setVisibility(Notification.VISIBILITY_SECRET)
        } else if (hideText || content.sensitive) {
            notification.setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(build(HIDDEN_TEXT).build())
        }
        // Others are tests, or stand for several reminders. While the text is hidden,
        // there is nothing to have read.
        if (content.pushed && !hide) {
            notificationActions(this, id, content.body).forEach { notification.addAction(it) }
        }
        getSystemService(NotificationManager::class.java).notify(id, notification.build())
    }
}
