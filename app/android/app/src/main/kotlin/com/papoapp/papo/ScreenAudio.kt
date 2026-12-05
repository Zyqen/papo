package com.papoapp.papo

import android.annotation.SuppressLint
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Process
import android.util.Log
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.OrientationAwareScreenCapturer
import com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter
import com.cloudwebrtc.webrtc.video.VideoCapturerInfo
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Som do compartilhamento de tela no Android (10 ou mais novo).
 *
 * O Android deixa gravar o som que os OUTROS apps estão tocando (vídeo, música, jogo)
 * usando a mesma permissão da captura de tela. O som do próprio Papo (as vozes da
 * chamada) fica de fora, então não volta para a chamada e não dá eco.
 *
 * O WebRTC do Android só tem uma entrada de som (o microfone), então o som da tela é
 * misturado nela DEPOIS do cancelamento de eco e da redução de ruído (que estragariam
 * a música). Por isso, enquanto o som da tela está ligado, o "mudo" é feito aqui:
 * a voz é zerada, mas o som da tela continua indo.
 */
object ScreenAudio : AudioProcessingAdapter.ExternalAudioFrameProcessing {
    private const val TAG = "PapoScreenAudio"
    private const val RATE = 48000
    private const val CAPACITY = RATE // até 1 s guardado
    private const val START_LEVEL = RATE * 40 / 1000 // junta 40 ms antes de começar a tocar
    private const val MAX_LEVEL = RATE * 200 / 1000 // passou de 200 ms de atraso: descarta o excesso

    private val lock = Any()
    private val ring = ShortArray(CAPACITY)
    private var readPos = 0
    private var size = 0
    private var playing = false
    private var scratch = ShortArray(RATE / 100 + 1)

    @Volatile private var record: AudioRecord? = null
    @Volatile private var running = false
    @Volatile private var micMuted = false
    private var registered = false

    val supported: Boolean get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

    /** Zera só a voz (o som da tela continua). Devolve false se não deu para ligar a mistura. */
    fun setMicMuted(muted: Boolean): Boolean {
        if (muted && !register()) return false
        micMuted = muted
        return true
    }

    /** Começa a gravar o som dos outros apps. Chamar logo depois de começar a compartilhar a tela. */
    @SuppressLint("MissingPermission") // a permissão do microfone já foi pedida para a chamada
    fun start(): Boolean {
        if (!supported || !register()) return false
        stopCapture()
        val projection = findProjection()
        if (projection == null) {
            Log.w(TAG, "não achei a captura de tela em andamento")
            return false
        }
        val rec = try {
            val config = AudioPlaybackCaptureConfiguration.Builder(projection)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                .excludeUid(Process.myUid()) // nunca o som do próprio Papo
                .build()
            val format = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(RATE)
                .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                .build()
            val minBuf = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            AudioRecord.Builder()
                .setAudioFormat(format)
                .setBufferSizeInBytes(maxOf(minBuf, RATE / 10 * 2) * 2)
                .setAudioPlaybackCaptureConfig(config)
                .build()
        } catch (e: Exception) {
            Log.w(TAG, "não deu para gravar o som da tela", e)
            return false
        }
        if (rec.state != AudioRecord.STATE_INITIALIZED) {
            rec.release()
            return false
        }
        try {
            rec.startRecording()
        } catch (e: Exception) {
            Log.w(TAG, "não deu para começar a gravar o som da tela", e)
            rec.release()
            return false
        }
        synchronized(lock) {
            readPos = 0
            size = 0
            playing = false
        }
        record = rec
        running = true
        Thread({ readLoop(rec) }, "PapoScreenAudio").start()
        return true
    }

    /** Para o som da tela e volta o microfone ao normal. */
    fun stop() {
        stopCapture()
        micMuted = false
    }

    private fun stopCapture() {
        running = false
        val rec = record ?: return
        record = null
        try {
            rec.stop()
        } catch (_: Exception) {
        }
        rec.release()
    }

    private fun register(): Boolean {
        if (registered) return true
        val controller = try {
            FlutterWebRTCPlugin.sharedSingleton?.audioProcessingController
        } catch (_: Exception) {
            null
        } ?: return false
        controller.capturePostProcessing.addProcessor(this)
        registered = true
        return true
    }

    private fun readLoop(rec: AudioRecord) {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
        val buf = ShortArray(RATE / 100) // 10 ms
        while (running && record === rec) {
            val n = try {
                rec.read(buf, 0, buf.size)
            } catch (_: Exception) {
                -1
            }
            if (n < 0) break // a captura de tela acabou
            if (n > 0) push(buf, n)
        }
    }

    private fun push(src: ShortArray, n: Int) = synchronized(lock) {
        for (i in 0 until n) {
            ring[(readPos + size) % CAPACITY] = src[i]
            if (size < CAPACITY) size++ else readPos = (readPos + 1) % CAPACITY
        }
        if (size > MAX_LEVEL) { // ficou atrasado: pula para perto do "agora"
            val drop = size - START_LEVEL
            readPos = (readPos + drop) % CAPACITY
            size -= drop
        }
    }

    /** Tira [count] amostras da fila. Devolve 0 enquanto ainda está juntando som. */
    private fun pull(dst: ShortArray, count: Int): Int = synchronized(lock) {
        if (!playing) {
            if (size < START_LEVEL) return 0
            playing = true
        }
        if (size < count) { // acabou o som guardado: espera juntar de novo (evita estalos)
            playing = false
            return 0
        }
        for (i in 0 until count) dst[i] = ring[(readPos + i) % CAPACITY]
        readPos = (readPos + count) % CAPACITY
        size -= count
        count
    }

    // --- Chamado pelo WebRTC a cada 10 ms de som do microfone (já sem eco e sem ruído) ---

    override fun initialize(sampleRateHz: Int, numChannels: Int) {}

    override fun reset(newRate: Int) {}

    override fun process(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
        val muted = micMuted
        val on = running
        if (!muted && !on) return
        val data = buffer.order(ByteOrder.nativeOrder()).asFloatBuffer()
        val frames = minOf(numFrames, data.capacity())
        if (frames <= 0) return
        if (muted) for (i in 0 until frames) data.put(i, 0f)
        if (!on) return

        // O WebRTC pode estar trabalhando em 16, 32 ou 48 kHz: converte do nosso 48 kHz.
        val rate = numFrames * 100
        val need = (frames.toLong() * RATE / rate).toInt()
        if (scratch.size < need) scratch = ShortArray(need)
        val got = pull(scratch, need)
        if (got == 0) return
        val step = got.toDouble() / frames
        for (i in 0 until frames) {
            val pos = i * step
            val j = pos.toInt()
            val a = scratch[j].toFloat()
            val b = if (j + 1 < got) scratch[j + 1].toFloat() else a
            val sample = a + (b - a) * (pos - j).toFloat()
            data.put(i, (data.get(i) + sample).coerceIn(-32768f, 32767f))
        }
    }

    // --- Acha a captura de tela que o flutter_webrtc abriu (o Android só deixa abrir uma) ---

    private fun findProjection(): MediaProjection? = try {
        val plugin = FlutterWebRTCPlugin.sharedSingleton
        val handler = plugin?.let { field(it, "methodCallHandler") }
        val gum = handler?.let { field(it, "getUserMediaImpl") }
        val capturers = gum?.let { field(it, "mVideoCapturers") } as? Map<*, *>
        capturers?.values?.toList()
            ?.mapNotNull { (it as? VideoCapturerInfo)?.capturer as? OrientationAwareScreenCapturer }
            ?.firstNotNullOfOrNull { field(it, "mediaProjection") as? MediaProjection }
    } catch (e: Exception) {
        Log.w(TAG, "erro procurando a captura de tela", e)
        null
    }

    private fun field(obj: Any, name: String): Any? {
        var c: Class<*>? = obj.javaClass
        while (c != null) {
            try {
                val f = c.getDeclaredField(name)
                f.isAccessible = true
                return f.get(obj)
            } catch (_: NoSuchFieldException) {
                c = c.superclass
            }
        }
        return null
    }
}
