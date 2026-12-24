package com.faridamp.anipricealert_native

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import java.io.File

/**
 * Universal Native Alert Audio & Vibration Player for ANI PriceAlert.
 * Plays high-priority audible alarms on STREAM_ALARM (follows the device's own
 * alarm volume) and triggers physical hardware vibration even on lockscreen or
 * in background.
 *
 * Supported sound identifiers:
 * - "system:<content-uri>" -> device ringtone/alarm from RingtoneManager
 * - "custom:<abs-path>"    -> user-imported audio copied into filesDir/custom_sounds
 * - "<raw_name>"           -> bundled res/raw/<raw_name> preset
 */
object AniPriceAlertAlertPlayer {
    private const val MAX_PLAYBACK_MS = 20_000L

    private var mediaPlayer: MediaPlayer? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var autoStopRunnable: Runnable? = null

    fun playAlarm(
        context: Context,
        soundName: String = "alarm_siren",
        vibrate: Boolean = true,
        @Suppress("UNUSED_PARAMETER") volume: Float = 1.0f,
        soundEnabled: Boolean = true
    ) {
        acquireWakeLock(context)

        // 1. Trigger hardware vibration
        if (vibrate) {
            triggerVibration(context)
        }

        // 2. Always stop any lingering audio first; only start MediaPlayer when soundEnabled is true.
        stopSoundOnly()
        if (!soundEnabled) {
            mainHandler.postDelayed(
                { releaseWakeLock() },
                if (vibrate) 2000L else 50L
            )
            return
        }

        // 3. Play audible alarm on STREAM_ALARM at full stream ratio (follows device alarm volume).
        try {
            val rawName = soundName.trim()
            val played = when {
                rawName.startsWith("custom:") -> {
                    val path = rawName.removePrefix("custom:").trim()
                    playFromFileOrFallback(context, path)
                }
                rawName.startsWith("system:") -> {
                    val uriStr = rawName.removePrefix("system:").trim()
                    playFromUriOrFallback(context, uriStr)
                }
                else -> {
                    playBundledRaw(context, rawName)
                }
            }
            if (!played) {
                if (!playSystemDefaultFallback(context)) {
                    releaseWakeLock()
                }
            }
        } catch (e: Exception) {
            android.util.Log.e("AniPriceAlertAlertPlayer", "Error playing alarm sound: $e")
            if (!playSystemDefaultFallback(context)) {
                releaseWakeLock()
            }
        }
    }

    private fun playFromFileOrFallback(context: Context, filePath: String): Boolean {
        val file = File(filePath)
        if (!file.exists() || !file.canRead() || file.length() <= 0L) {
            android.util.Log.w("AniPriceAlertAlertPlayer", "Custom sound missing/unreadable: $filePath")
            return playBundledRaw(context, "alarm_siren")
        }
        return try {
            startMediaPlayer { mp -> mp.setDataSource(file.absolutePath) }
        } catch (e: Exception) {
            android.util.Log.w("AniPriceAlertAlertPlayer", "Custom sound failed ($filePath): $e")
            playBundledRaw(context, "alarm_siren")
        }
    }

    private fun playFromUriOrFallback(context: Context, uriString: String): Boolean {
        if (uriString.isEmpty()) return playBundledRaw(context, "alarm_siren")
        return try {
            val uri = Uri.parse(uriString)
            startMediaPlayer { mp -> mp.setDataSource(context, uri) }
        } catch (e: Exception) {
            android.util.Log.w("AniPriceAlertAlertPlayer", "System ringtone failed ($uriString): $e")
            playBundledRaw(context, "alarm_siren")
        }
    }

    private fun playBundledRaw(context: Context, soundName: String): Boolean {
        val cleanSound = soundName.replace(".wav", "").replace(".mp3", "").lowercase().trim()
        val resId = context.resources.getIdentifier(cleanSound, "raw", context.packageName).let {
            if (it != 0) it else context.resources.getIdentifier("alarm_siren", "raw", context.packageName)
        }
        if (resId == 0) return false
        val uri = Uri.parse("android.resource://${context.packageName}/$resId")
        return startMediaPlayer { mp -> mp.setDataSource(context, uri) }
    }

    private fun playSystemDefaultFallback(context: Context): Boolean {
        val candidates = listOf(
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        ).filterNotNull()
        for (uri in candidates) {
            try {
                if (startMediaPlayer { mp -> mp.setDataSource(context, uri) }) {
                    return true
                }
            } catch (_: Exception) {}
        }
        return false
    }

    private fun startMediaPlayer(configureDataSource: (MediaPlayer) -> Unit): Boolean {
        val player = MediaPlayer()
        mediaPlayer = player

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
        } else {
            @Suppress("DEPRECATION")
            player.setAudioStreamType(AudioManager.STREAM_ALARM)
        }

        configureDataSource(player)
        // Always 1.0f so loudness strictly follows the device's Alarm Volume setting.
        player.setVolume(1.0f, 1.0f)
        player.isLooping = false

        player.setOnCompletionListener { mp ->
            cancelAutoStop()
            try {
                mp.release()
            } catch (_: Exception) {}
            if (mediaPlayer == mp) {
                mediaPlayer = null
            }
            releaseWakeLock()
        }

        player.setOnErrorListener { mp, _, _ ->
            cancelAutoStop()
            try {
                mp.release()
            } catch (_: Exception) {}
            if (mediaPlayer == mp) {
                mediaPlayer = null
            }
            releaseWakeLock()
            true
        }

        player.prepare()
        player.start()
        scheduleAutoStop()
        return true
    }

    private fun scheduleAutoStop() {
        cancelAutoStop()
        val runnable = Runnable {
            stopSoundOnly()
            releaseWakeLock()
        }
        autoStopRunnable = runnable
        mainHandler.postDelayed(runnable, MAX_PLAYBACK_MS)
    }

    private fun cancelAutoStop() {
        autoStopRunnable?.let { mainHandler.removeCallbacks(it) }
        autoStopRunnable = null
    }

    fun triggerVibration(context: Context) {
        try {
            val pattern = longArrayOf(0, 500, 200, 500, 200, 500)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vibratorManager = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                val vibrator = vibratorManager?.defaultVibrator ?: context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                vibrator?.vibrate(VibrationEffect.createWaveform(pattern, -1))
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                vibrator?.vibrate(VibrationEffect.createWaveform(pattern, -1))
            } else {
                @Suppress("DEPRECATION")
                val vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                @Suppress("DEPRECATION")
                vibrator?.vibrate(pattern, -1)
            }
        } catch (e: Exception) {
            android.util.Log.e("AniPriceAlertAlertPlayer", "Error triggering vibration: $e")
        }
    }

    fun stop(context: Context? = null) {
        stopSoundOnly()
        try {
            context?.let { ctx ->
                val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vibratorManager = ctx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vibratorManager?.defaultVibrator ?: ctx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                } else {
                    ctx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                vibrator?.cancel()
            }
        } catch (_: Exception) {}
        releaseWakeLock()
    }

    private fun stopSoundOnly() {
        cancelAutoStop()
        try {
            mediaPlayer?.let { mp ->
                if (mp.isPlaying) {
                    mp.stop()
                }
                mp.release()
            }
            mediaPlayer = null
        } catch (_: Exception) {}
    }

    private fun acquireWakeLock(context: Context) {
        try {
            if (wakeLock == null) {
                val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
                wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "anipricealert:alert_audio_lock")
            }
            wakeLock?.acquire(MAX_PLAYBACK_MS + 2000L)
        } catch (_: Exception) {}
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {}
    }
}
