package com.example.firefly

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings

class Haptics(private val ctx: Context) {
    private enum class Usage { TOUCH, NOTIFICATION, RINGTONE }

    private val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= 31) {
        (ctx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
    } else {
        @Suppress("DEPRECATION") ctx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
    }

    val hasMotor: Boolean get() = vibrator?.hasVibrator() == true
    val systemTouchFeedback: Boolean
        get() = try {
            Settings.System.getInt(
                ctx.contentResolver, Settings.System.HAPTIC_FEEDBACK_ENABLED, 1
            ) != 0
        } catch (_: Exception) {
            true
        }

    fun perform(kind: String, force: Boolean = false): Boolean {
        val v = vibrator ?: return false
        return v.hasVibrator() && try {
            when (kind) {
                "tick" -> play(
                    v,
                    predefined(v, VibrationEffect.EFFECT_TICK) ?: oneShot(v, 12, 80),
                    usage(force, Usage.TOUCH)
                )

                "click" -> play(
                    v,
                    predefined(v, VibrationEffect.EFFECT_CLICK) ?: oneShot(v, 20, 140),
                    usage(force, Usage.TOUCH)
                )

                "heavy" -> play(
                    v,
                    predefined(v, VibrationEffect.EFFECT_HEAVY_CLICK) ?: oneShot(v, 35, 220),
                    usage(force, Usage.TOUCH)
                )

                "message" -> play(
                    v,
                    VibrationEffect.createWaveform(longArrayOf(0, 25, 70, 25), -1),
                    Usage.NOTIFICATION
                )

                "ring" -> play(
                    v,
                    VibrationEffect.createWaveform(longArrayOf(0, 700, 500, 700, 1200), 0),
                    Usage.RINGTONE
                )

                else -> false
            }
        } catch (_: Exception) {
            false
        }
    }

    fun stop() {
        try {
            vibrator?.cancel()
        } catch (_: Exception) {
        }
    }

    private fun usage(force: Boolean, normal: Usage) = if (force) Usage.NOTIFICATION else normal

    private fun predefined(v: Vibrator, effectId: Int): VibrationEffect? {
        return try {
            if (Build.VERSION.SDK_INT >= 30 && v.areAllEffectsSupported(effectId) != Vibrator.VIBRATION_EFFECT_SUPPORT_YES) return null
            VibrationEffect.createPredefined(effectId)
        } catch (_: Exception) {
            null
        }
    }

    private fun oneShot(v: Vibrator, ms: Long, amplitude: Int): VibrationEffect =
        VibrationEffect.createOneShot(
            ms, if (v.hasAmplitudeControl()) amplitude else VibrationEffect.DEFAULT_AMPLITUDE
        )

    private fun play(v: Vibrator, effect: VibrationEffect, usage: Usage): Boolean {
        if (Build.VERSION.SDK_INT >= 33) {
            val u = when (usage) {
                Usage.TOUCH -> VibrationAttributes.USAGE_TOUCH
                Usage.NOTIFICATION -> VibrationAttributes.USAGE_NOTIFICATION
                Usage.RINGTONE -> VibrationAttributes.USAGE_RINGTONE
            }
            v.vibrate(effect, VibrationAttributes.createForUsage(u))
        } else {
            val u = when (usage) {
                Usage.TOUCH -> AudioAttributes.USAGE_ASSISTANCE_SONIFICATION
                Usage.NOTIFICATION -> AudioAttributes.USAGE_NOTIFICATION
                Usage.RINGTONE -> AudioAttributes.USAGE_NOTIFICATION_RINGTONE
            }
            val attrs = AudioAttributes.Builder().setUsage(u)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            @Suppress("DEPRECATION") v.vibrate(effect, attrs)
        }
        return true
    }
}
