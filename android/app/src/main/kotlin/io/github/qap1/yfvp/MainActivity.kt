package io.github.qap1.yfvp

import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.AudioManager
import android.media.MediaCodecList
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Rational
import android.view.OrientationEventListener
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import kotlin.math.roundToInt

/** What only the phone itself can do: the small window over other apps, light and sound, and what other apps hand over. */
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null

    /** Leaving yfvp makes it small, as long as this is true. */
    private var leaveSmall = false
    private var shape = Rational(16, 9)
    private var sideways = false
    private var turning: OrientationEventListener? = null

    /** What yfvp was opened with, until the app asks for it. */
    private var early: Map<String, String?>? = null

    /** The app lives on while Android throws this away and makes a new one, so it asks only once. */
    private val ready get() = flutterEngine != null && asked?.get() === flutterEngine

    companion object {
        private var asked: WeakReference<FlutterEngine>? = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yfvp/phone").apply {
            setMethodCallHandler { call, result -> answer(call, result) }
        }
        // Coming back through the list of open apps brings the old question along. It was answered then.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) take(intent)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onStart() {
        super.onStart()
        turning = object : OrientationEventListener(this) {
            override fun onOrientationChanged(degrees: Int) {
                if (degrees == ORIENTATION_UNKNOWN) return
                val now = when (degrees) {
                    in 60..120, in 240..300 -> true
                    in 0..30, in 330..359, in 150..210 -> false
                    else -> return
                }
                // Somebody who switched turning off for the whole phone does not want it here either.
                val free = Settings.System.getInt(contentResolver, Settings.System.ACCELEROMETER_ROTATION, 0) == 1
                if (sideways == (now && free)) return
                sideways = now && free
                channel?.invokeMethod("sideways", sideways)
            }
        }.also { if (it.canDetectOrientation()) it.enable() }
    }

    override fun onStop() {
        turning?.disable()
        turning = null
        super.onStop()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        take(intent)
    }

    private fun answer(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ready" -> {
                asked = WeakReference(flutterEngine)
                result.success(early)
                early = null
            }
            "canSmall" -> result.success(canSmall)
            "small" -> result.success(goSmall())
            "large" -> {
                startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT))
                result.success(null)
            }
            "leave" -> {
                leaveSmall = call.argument<Boolean>("small") == true
                val w = call.argument<Int>("width") ?: 16
                val h = call.argument<Int>("height") ?: 9
                shape = fit(w, h)
                if (canSmall && Build.VERSION.SDK_INT >= 26) setPictureInPictureParams(params())
                result.success(null)
            }
            "light" -> {
                call.argument<Double>("to")?.let { to ->
                    window.attributes = window.attributes.apply { screenBrightness = to.toFloat().coerceIn(0.01f, 1f) }
                }
                val own = window.attributes.screenBrightness
                result.success(
                    if (own >= 0) own.toDouble()
                    else Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128) / 255.0,
                )
            }
            "sound" -> {
                val a = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val most = a.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                val to = call.argument<Double>("to")
                if (to != null) a.setStreamVolume(AudioManager.STREAM_MUSIC, (to * most).roundToInt().coerceIn(0, most), 0)
                result.success(to ?: (a.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / most))
            }
            "free" -> {
                val c = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                result.success(!c.isActiveNetworkMetered)
            }
            "codecs" -> result.success(codecs())
            "home" -> result.success(moveTaskToBack(true))
            "busy" -> {
                val i = Intent(this, SaveService::class.java)
                if (call.argument<Boolean>("on") == true) {
                    i.putExtra("title", call.argument<String>("title"))
                    i.putExtra("part", call.argument<Int>("part") ?: -1)
                    // Android only lets an app begin this while somebody looks at it.
                    try {
                        ContextCompat.startForegroundService(this, i)
                    } catch (_: IllegalStateException) {
                    }
                } else {
                    stopService(i)
                }
                result.success(null)
            }
            "askNotices" -> {
                if (Build.VERSION.SDK_INT >= 33 &&
                    checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                ) {
                    requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 1)
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // The small window

    private val canSmall
        get() = Build.VERSION.SDK_INT >= 26 && packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    /** Android refuses a window that is much longer than wide. */
    private fun fit(w: Int, h: Int): Rational {
        if (w <= 0 || h <= 0) return Rational(16, 9)
        val r = w.toDouble() / h
        return when {
            r > 2.39 -> Rational(239, 100)
            r < 1 / 2.39 -> Rational(100, 239)
            else -> Rational(w, h)
        }
    }

    @RequiresApi(26)
    private fun params() = PictureInPictureParams.Builder().setAspectRatio(shape).apply {
        if (Build.VERSION.SDK_INT >= 31) {
            setAutoEnterEnabled(leaveSmall)
            setSeamlessResizeEnabled(true)
        }
    }.build()

    private fun goSmall(): Boolean {
        if (!canSmall || Build.VERSION.SDK_INT < 26) return false
        return try {
            enterPictureInPictureMode(params())
        } catch (_: IllegalStateException) {
            false
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // From Android 12 on the system does it by itself.
        if (leaveSmall && Build.VERSION.SDK_INT in 26..30) goSmall()
    }

    override fun onPictureInPictureModeChanged(small: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(small, newConfig)
        channel?.invokeMethod("small", small)
        // It was closed with its own cross, and not opened again.
        if (!small && !lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) channel?.invokeMethod("closed", null)
    }

    /** The kinds of pictures this phone has a part of its own for. The others would cost a lot of battery. */
    private fun codecs(): List<String> {
        val kinds = mapOf("video/av01" to "av01", "video/x-vnd.on2.vp9" to "vp9", "video/avc" to "avc1")
        val all = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { !it.isEncoder }
        return kinds.filter { (type, _) ->
            all.any { c ->
                c.supportedTypes.any { it.equals(type, true) } &&
                    if (Build.VERSION.SDK_INT >= 29) c.isHardwareAccelerated
                    else !c.name.startsWith("OMX.google") && !c.name.startsWith("c2.android")
            }
        }.values.toList()
    }

    // What other apps hand over

    private fun take(i: Intent) {
        val uri: Uri? = if (i.action == Intent.ACTION_VIEW) i.data else null
        val text = if (i.action == Intent.ACTION_SEND) i.getStringExtra(Intent.EXTRA_TEXT) else null
        @Suppress("DEPRECATION")
        val file = if (i.action == Intent.ACTION_SEND && text == null) i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) else null
        val what = (uri ?: file)?.toString() ?: text ?: return
        val m = mapOf("what" to what, "name" to (uri ?: file)?.let { nameOf(it) })
        if (ready) channel?.invokeMethod("open", m) else early = m
    }

    private fun nameOf(u: Uri): String? {
        if (u.scheme != "content") return null
        return try {
            contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }
}
