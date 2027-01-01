package com.remindersapp.reminders

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/** Shows reminders that the server pushed, also while the app isn't running. */
class PushService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val data = message.data
        val app = application as App
        app.notify(
            data["id"]?.toIntOrNull() ?: return,
            "Reminder",
            data["message"] ?: return,
            (data["time"]?.toLongOrNull() ?: return) * 1000,
        )
    }

    // A new token is sent to the server the next time the app is opened.
    override fun onNewToken(token: String) {}
}
