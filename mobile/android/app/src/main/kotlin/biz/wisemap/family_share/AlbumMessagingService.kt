package biz.wisemap.family_share

import android.app.ActivityManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugins.firebase.messaging.ContextHolder
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingStore

class AlbumMessagingService : FlutterFirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val payload = message.data
        if (payload["album"] != "notices" || payload["grouped"] != "true" || isForeground()) return
        val id = message.messageId ?: return
        val title = payload["title"] ?: return
        val body = payload["body"] ?: return
        val manager = getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(channel, "アルバムのお知らせ", NotificationManager.IMPORTANCE_HIGH)
            )
        }
        val tag = "$channel:$id"
        val pending = manager.activeNotifications.filter {
            it.tag?.startsWith("$channel:") == true && it.tag != tag
        }
        val grouped = pending.isNotEmpty()
        val builder = notification(title, body, notificationIntent(message))
            .setStyle(Notification.BigTextStyle().bigText(body))
        if (grouped) {
            for (item in pending) {
                if (item.notification.group == channel) continue
                val child = Notification.Builder.recoverBuilder(this, item.notification)
                    .setOnlyAlertOnce(true)
                    .setGroup(channel)
                    .alertChildrenOnly()
                    .build()
                manager.notify(item.tag, item.id, child)
            }
            builder.setGroup(channel).alertChildrenOnly()
            val summary = RemoteMessage.Builder(packageName)
                .setMessageId("$id.summary")
                .addData("album", "notices")
                .build()
            val count = pending.size + 1
            manager.notify(channel, 0, notification(title, "$count 件のお知らせ", notificationIntent(summary))
                .setGroup(channel)
                .setGroupSummary(true)
                .setDefaults(0)
                .alertChildrenOnly()
                .setOnlyAlertOnce(true)
                .build())
        }
        manager.notify(tag, 0, builder.build())
    }

    private fun Notification.Builder.alertChildrenOnly(): Notification.Builder {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN)
        }
        return this
    }

    private fun isForeground(): Boolean {
        if (getSystemService(KeyguardManager::class.java).isKeyguardLocked) return false
        return getSystemService(ActivityManager::class.java).runningAppProcesses?.any {
            it.processName == packageName &&
                it.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
        } == true
    }

    private fun notificationIntent(message: RemoteMessage): PendingIntent {
        val id = checkNotNull(message.messageId)
        // Use the same stored message format as FlutterFire's standard notification taps.
        ContextHolder.setApplicationContext(applicationContext)
        FlutterFirebaseMessagingStore.getInstance().storeFirebaseMessage(message)
        val intent = Intent(this, MainActivity::class.java)
            .setAction("$packageName.notice.$id")
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("google.message_id", id)
        return PendingIntent.getActivity(
            this, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    @Suppress("DEPRECATION")
    private fun notification(title: String, body: String, tap: PendingIntent): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channel)
        } else {
            Notification.Builder(this)
                .setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }
        val size = (48 * resources.displayMetrics.density).toInt()
        val icon = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        getDrawable(R.mipmap.ic_launcher)?.apply {
            setBounds(0, 0, size, size)
            draw(Canvas(icon))
        }
        return builder
            .setSmallIcon(R.drawable.ic_notification)
            .setLargeIcon(icon)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(tap)
            .setAutoCancel(true)
    }

    private companion object {
        const val channel = "sukusuku_album"
    }
}