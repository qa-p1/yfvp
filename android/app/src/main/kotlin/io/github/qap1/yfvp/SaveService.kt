package io.github.qap1.yfvp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/** Lets a video that is being saved be finished while another app is open. It shows how far it is, and ends with the last one. */
class SaveService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = note(intent?.getStringExtra("title") ?: "yfvp", intent?.getIntExtra("part", -1) ?: -1)
        try {
            ServiceCompat.startForeground(
                this, 7, n, if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0,
            )
        } catch (_: IllegalStateException) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    /** Android gives this six hours a day. What is left goes on when yfvp is opened again. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    private fun note(title: String, part: Int): Notification {
        val id = "io.github.qap1.yfvp.saving"
        if (Build.VERSION.SDK_INT >= 26) {
            val c = NotificationChannel(id, "Saving videos", NotificationManager.IMPORTANCE_LOW)
            c.setShowBadge(false)
            getSystemService(NotificationManager::class.java).createNotificationChannel(c)
        }
        val open = PendingIntent.getActivity(
            this, 0, packageManager.getLaunchIntentForPackage(packageName), PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, id)
            .setSmallIcon(R.drawable.ic_stat_yfvp)
            .setContentTitle(title)
            .setContentText(if (part < 0) "Saving" else "Saving, $part%")
            .setProgress(100, part.coerceAtLeast(0), part < 0)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .build()
    }
}
