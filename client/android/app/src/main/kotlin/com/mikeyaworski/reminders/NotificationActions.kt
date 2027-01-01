package com.mikeyaworski.reminders

import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

private const val ID = "id"

/** The buttons of a notification. They work without opening the app. */
fun notificationActions(context: Context, id: Int, message: String): List<Notification.Action> {
    val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    val read = PendingIntent.getBroadcast(
        context, id, Intent(context, MarkReadReceiver::class.java).putExtra(ID, id), flags,
    )
    val link = onlyLink(message)?.let {
        // Android only lets a notification open something through an activity.
        val open = Intent(context, LinkActivity::class.java)
            .setData(Uri.parse(it).normalizeScheme())
            .putExtra(ID, id)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        PendingIntent.getActivity(context, id, open, flags)
    }
    return listOfNotNull(
        Notification.Action.Builder(null, "Mark as read", read).build(),
        link?.let { Notification.Action.Builder(null, "Open link", it).build() },
    )
}

class MarkReadReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = markRead(context, intent)
}

/** Opens the link of a reminder, and is never seen itself. */
class LinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            startActivity(Intent(Intent.ACTION_VIEW, intent.data).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            markRead(this, intent)
        } catch (e: RuntimeException) {
            Toast.makeText(this, "The link couldn't be opened.", Toast.LENGTH_LONG).show()
        }
        finish()
    }
}

/** Takes the notification away, and tells the server as soon as there is internet. */
private fun markRead(context: Context, intent: Intent) {
    val id = intent.getIntExtra(ID, 0)
    context.getSystemService(NotificationManager::class.java).cancel(id)
    val scheduler = context.getSystemService(JobScheduler::class.java)
    fun job() = JobInfo.Builder(id, ComponentName(context, MarkReadJob::class.java))
        .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
    // Android limits how many jobs may run right away.
    val now = Build.VERSION.SDK_INT >= 31 &&
        scheduler.schedule(job().setExpedited(true).build()) == JobScheduler.RESULT_SUCCESS
    if (!now) scheduler.schedule(job().build())
}

/** Marks the reminder with the job's ID as read, on all devices. */
class MarkReadJob : JobService() {
    override fun onStartJob(job: JobParameters): Boolean {
        thread {
            val again = try {
                send(job.jobId)
            } catch (e: IOException) {
                Log.w("Reminders", "Marking as read failed", e)
                true
            }
            jobFinished(job, again)
        }
        return true
    }

    override fun onStopJob(job: JobParameters) = true

    /** Returns whether to try again later. */
    private fun send(id: Int): Boolean {
        // Written by lib/app_model.dart. Without a token, the user logged out.
        val login = JSONObject((application as App).store.getString("store", null) ?: return false)
        if (login.isNull("token")) return false
        val connection = URL("${login.getString("server")}/api/notifications").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "PUT"
            connection.connectTimeout = 15_000
            connection.readTimeout = 15_000
            connection.doOutput = true
            connection.setRequestProperty("Authorization", "Bearer ${login.getString("token")}")
            connection.setRequestProperty("Content-Type", "application/json")
            val body = JSONObject().put("ids", JSONArray().put(id)).put("unread", false)
            connection.outputStream.use { it.write(body.toString().toByteArray()) }
            return connection.responseCode >= 500
        } finally {
            connection.disconnect()
        }
    }
}
