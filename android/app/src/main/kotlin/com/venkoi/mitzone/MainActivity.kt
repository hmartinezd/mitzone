package com.venkoi.mitzone

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterActivity() {
    private var presenceAudio: MethodChannel? = null
    private var pool: SoundPool? = null
    private var stream = 0
    private var resumed = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val sounds = SoundPool.Builder().setMaxStreams(1).setAudioAttributes(attributes).build()
        pool = sounds
        val ready = mutableSetOf<Int>()
        sounds.setOnLoadCompleteListener { _, sample, status ->
            if (status == 0) ready.add(sample)
        }
        val samples = mapOf(
            "activate" to loadCue(sounds, "presence-on.wav"),
            "stop" to loadCue(sounds, "presence-off.wav"),
        )
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        presenceAudio = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.venkoi.mitzone/presence_audio",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                val sample = samples[call.method]
                if (sample == null) {
                    result.notImplemented()
                } else {
                    if (resumed && sample in ready &&
                        audioManager.ringerMode == AudioManager.RINGER_MODE_NORMAL
                    ) {
                        sounds.stop(stream)
                        stream = sounds.play(sample, 1f, 1f, 1, 0, 1f)
                    }
                    result.success(null)
                }
            }
        }
    }

    private fun loadCue(sounds: SoundPool, file: String): Int {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/audio/$file")
        return try {
            assets.openFd(key).use { sounds.load(it, 1) }
        } catch (_: IOException) {
            0
        }
    }

    override fun onResume() {
        super.onResume()
        resumed = true
    }

    override fun onPause() {
        resumed = false
        pool?.stop(stream)
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        presenceAudio?.setMethodCallHandler(null)
        presenceAudio = null
        pool?.release()
        pool = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
