package com.example.firefly

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler

class CallAudio(ctx: Context, private val sendPcm: (ByteArray) -> Unit) {
    companion object {
        const val RATE = 16_000
        const val FRAME = 640
    }

    private val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    @Volatile
    private var running = false

    @Volatile
    var muted = false
    private var recorder: AudioRecord? = null
    private var track: AudioTrack? = null
    private var echo: AcousticEchoCanceler? = null
    private var previousMode = AudioManager.MODE_NORMAL

    @SuppressLint("MissingPermission")
    fun start() {
        if (running) return
        previousMode = am.mode
        am.mode = AudioManager.MODE_IN_COMMUNICATION

        val minRec = AudioRecord.getMinBufferSize(
            RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT
        )
        val rec = AudioRecord(
            MediaRecorder.AudioSource.VOICE_COMMUNICATION,
            RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minRec, FRAME * 8)
        )
        if (rec.state != AudioRecord.STATE_INITIALIZED) {
            rec.release()
            am.mode = previousMode
            throw IllegalStateException("Microphone unavailable")
        }
        if (AcousticEchoCanceler.isAvailable()) {
            echo = AcousticEchoCanceler.create(rec.audioSessionId)?.also { it.enabled = true }
        }

        val minTrack = AudioTrack.getMinBufferSize(
            RATE, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT
        )
        val trk = AudioTrack.Builder().setAudioAttributes(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
        ).setAudioFormat(
            AudioFormat.Builder().setSampleRate(RATE).setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build()
        ).setBufferSizeInBytes(maxOf(minTrack, FRAME * 10)).setTransferMode(AudioTrack.MODE_STREAM)
            .build()

        recorder = rec
        track = trk
        running = true
        rec.startRecording()
        trk.play()

        Thread {
            val buf = ByteArray(FRAME)
            while (running) {
                val n = rec.read(buf, 0, FRAME)
                if (n > 0 && !muted) {
                    try {
                        sendPcm(buf.copyOf(n))
                    } catch (_: Exception) {
                    }
                } else if (n < 0) {
                    break
                }
            }
        }.apply {
            isDaemon = true
            name = "firefly-mic"
            start()
        }
    }

    fun play(pcm: ByteArray) {
        track?.write(pcm, 0, pcm.size, AudioTrack.WRITE_NON_BLOCKING)
    }

    @Suppress("DEPRECATION")
    fun setSpeaker(on: Boolean) {
        am.isSpeakerphoneOn = on
    }

    @Suppress("DEPRECATION")
    fun stop() {
        if (!running) return
        running = false
        try {
            recorder?.stop()
        } catch (_: Exception) {
        }
        recorder?.release()
        echo?.release()
        try {
            track?.stop()
        } catch (_: Exception) {
        }
        track?.release()
        recorder = null
        track = null
        echo = null
        am.isSpeakerphoneOn = false
        am.mode = previousMode
    }
}
