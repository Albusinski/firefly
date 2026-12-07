package com.example.firefly

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person


object Notifications {
    const val CH_MESSAGES = "messages_v1"
    const val CH_CALLS = "calls_v1"
    const val CH_SERVICE = "service_v1"

    const val ACTION_OPEN_CHAT = "firefly.OPEN_CHAT"
    const val ACTION_OPEN_CALL = "firefly.OPEN_CALL"
    const val ACTION_ACCEPT_CALL = "firefly.ACCEPT_CALL"
    const val EXTRA_CONV = "firefly.convId"

    const val SERVICE_NOTIFICATION_ID = 7001
    private const val CALL_NOTIFICATION_ID = 7002
    private const val MESSAGE_ID = 1

    fun declineAction(ctx: Context) = "${ctx.packageName}.DECLINE_CALL"
    fun hangupAction(ctx: Context) = "${ctx.packageName}.HANGUP_CALL"

    private class Entry(val id: String, val sender: String, val text: String, val time: Long)

    private val history = HashMap<String, MutableList<Entry>>()

    fun enabled(ctx: Context): Boolean =
        NotificationManagerCompat.from(ctx).areNotificationsEnabled()

    fun ensureChannels(ctx: Context) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CH_MESSAGES) == null) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CH_MESSAGES,
                    "Messages",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "New messages and files"
                    enableVibration(true)
                    setShowBadge(true)
                })
        }
        if (nm.getNotificationChannel(CH_CALLS) == null) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CH_CALLS,
                    "Incoming calls",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Voice calls from nearby contacts"
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 700, 500, 700, 1200)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    setSound(
                        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
                    )
                })
        }
        if (nm.getNotificationChannel(CH_SERVICE) == null) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CH_SERVICE,
                    "Connection",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Shown while Firefly keeps a nearby connection alive"
                    setShowBadge(false)
                })
        }
    }

    private fun smallIcon(ctx: Context): Int {
        val id = ctx.resources.getIdentifier("ic_stat_firefly", "drawable", ctx.packageName)
        return if (id != 0) id else android.R.drawable.stat_notify_chat
    }

    private fun activity(
        ctx: Context,
        action: String,
        convId: String?,
        request: Int
    ): PendingIntent {
        val i = Intent(ctx, MainActivity::class.java).setAction(action)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra(EXTRA_CONV, convId)
        return PendingIntent.getActivity(
            ctx,
            request,
            i,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    private fun broadcast(ctx: Context, action: String, request: Int): PendingIntent {
        val i = Intent(action).setPackage(ctx.packageName)
        return PendingIntent.getBroadcast(
            ctx,
            request,
            i,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    private fun post(ctx: Context, tag: String?, id: Int, n: Notification) {
        try {
            if (tag == null) NotificationManagerCompat.from(ctx)
                .notify(id, n) else NotificationManagerCompat.from(ctx).notify(tag, id, n)
        } catch (_: SecurityException) {
        }
    }

    fun message(
        ctx: Context,
        convId: String,
        title: String,
        isGroup: Boolean,
        msgId: String,
        sender: String,
        text: String,
        timeMs: Long
    ) {
        ensureChannels(ctx)
        val shown = synchronized(history) {
            val l = history.getOrPut(convId) { mutableListOf() }
            if (l.any { it.id == msgId }) return
            l.add(Entry(msgId, sender, text, timeMs))
            while (l.size > 8) l.removeAt(0)
            l.toList()
        }
        val style = NotificationCompat.MessagingStyle(Person.Builder().setName("You").build())
        if (isGroup) style.setConversationTitle(title).setGroupConversation(true)
        for (e in shown) style.addMessage(
            e.text,
            e.time,
            Person.Builder().setName(e.sender).build()
        )

        val n = NotificationCompat.Builder(ctx, CH_MESSAGES).setSmallIcon(smallIcon(ctx))
            .setContentTitle(title).setContentText(text).setStyle(style)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE).setWhen(timeMs)
            .setAutoCancel(true)
            .setContentIntent(activity(ctx, ACTION_OPEN_CHAT, convId, convId.hashCode())).build()
        post(ctx, convId, MESSAGE_ID, n)
    }

    fun cancelConversation(ctx: Context, convId: String) {
        synchronized(history) { history.remove(convId) }
        try {
            NotificationManagerCompat.from(ctx).cancel(convId, MESSAGE_ID)
        } catch (_: Exception) {
        }
    }

    fun incomingCall(ctx: Context, peerId: String, name: String) {
        ensureChannels(ctx)
        val person = Person.Builder().setName(name).setImportant(true).build()
        val open = activity(ctx, ACTION_OPEN_CALL, peerId, 2)
        val accept = activity(ctx, ACTION_ACCEPT_CALL, peerId, 3)
        val decline = broadcast(ctx, declineAction(ctx), 4)
        val n = NotificationCompat.Builder(ctx, CH_CALLS).setSmallIcon(smallIcon(ctx))
            .setContentTitle(name).setContentText("Incoming voice call")
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC).setOngoing(true)
            .setAutoCancel(false).setTimeoutAfter(40_000).setFullScreenIntent(open, true)
            .setContentIntent(open)
            .setStyle(NotificationCompat.CallStyle.forIncomingCall(person, decline, accept)).build()
        post(ctx, null, CALL_NOTIFICATION_ID, n)
    }

    fun cancelCall(ctx: Context) {
        try {
            NotificationManagerCompat.from(ctx).cancel(CALL_NOTIFICATION_ID)
        } catch (_: Exception) {
        }
    }

    fun cancelAll(ctx: Context) {
        synchronized(history) { history.clear() }
        try {
            NotificationManagerCompat.from(ctx).cancelAll()
        } catch (_: Exception) {
        }
    }

    fun serviceNotification(ctx: Context, text: String, inCall: Boolean): Notification {
        ensureChannels(ctx)
        val open = Intent(
            ctx,
            MainActivity::class.java
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val b = NotificationCompat.Builder(ctx, CH_SERVICE).setSmallIcon(smallIcon(ctx))
            .setContentTitle("Firefly").setContentText(text).setOngoing(true).setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(
                PendingIntent.getActivity(
                    ctx,
                    5,
                    open,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                )
            )
        if (inCall) b.addAction(0, "End call", broadcast(ctx, hangupAction(ctx), 6))
        return b.build()
    }
}
