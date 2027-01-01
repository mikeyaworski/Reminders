package com.mikeyaworski.reminders

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.app.Notification
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions

private const val CHANNEL = "reminders"
private val FIREBASE_KEYS = listOf("projectId", "senderId", "appId", "apiKey")

/** Also runs when a push notification starts the app in the background. */
class App : Application() {
    val store by lazy { getSharedPreferences("reminders", Context.MODE_PRIVATE)!! }

    /** The key of the messages, once logged in. */
    var messageKey: String?
        get() = store.getString("messageKey", null)
        set(key) = store.edit().putString("messageKey", key).apply()

    override fun onCreate() {
        super.onCreate()
        val channel = NotificationChannel(CHANNEL, "Reminders", NotificationManager.IMPORTANCE_HIGH)
        channel.enableVibration(true)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)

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

    fun notify(id: Int, title: String, body: String, time: Long = System.currentTimeMillis()) {
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, ReminderActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_bell)
            .setColor(accentColor())
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setWhen(time)
            .setShowWhen(true)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        getSystemService(NotificationManager::class.java).notify(id, notification)
    }
}
