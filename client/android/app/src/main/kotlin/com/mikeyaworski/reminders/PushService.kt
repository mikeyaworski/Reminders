package com.mikeyaworski.reminders

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/** Decrypts and shows reminders that the server pushed, also while the app isn't running. */
class PushService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val data = message.data
        val app = application as App
        app.notify(
            data["id"]?.toIntOrNull() ?: return,
            "Reminder",
            app.messageKey?.let { Crypto.open(it, data["message"] ?: return) } ?: HIDDEN_TEXT,
            (data["time"]?.toLongOrNull() ?: return) * 1000,
            // Missing if the server is older than the app.
            sensitive = data["sensitive"] == "true",
            silent = data["silent"] == "true",
            pushed = true,
        )
    }

    // A new token is sent to the server the next time the app is opened.
    override fun onNewToken(token: String) {}
}
