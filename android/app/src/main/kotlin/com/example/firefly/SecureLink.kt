package com.example.firefly

import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.net.Socket
import java.nio.ByteBuffer
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.spec.ECGenParameterSpec
import java.security.spec.X509EncodedKeySpec
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import javax.crypto.Cipher
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec


class SecureLink(
    private val socket: Socket,
    val isInitiator: Boolean,
    private val mediaDir: File,
    private val pool: Executor,
    private val listener: Listener,
) {
    interface Listener {
        fun onReady(link: SecureLink)
        fun onApp(link: SecureLink, json: String)
        fun onAudio(link: SecureLink, pcm: ByteArray)
        fun onFileStart(link: SecureLink, transferId: String, meta: String)
        fun onFileProgress(transferId: String, incoming: Boolean, bytes: Long, total: Long)
        fun onFileDone(transferId: String, path: String, meta: String)
        fun onFileSent(transferId: String)
        fun onFileFailed(transferId: String, incoming: Boolean, reason: String)
        fun onClosed(link: SecureLink, reason: String)
    }

    companion object {
        const val T_PLAIN = 0
        const val T_AUTH = 1
        const val T_APP = 2
        const val T_FILE_HEADER = 3
        const val T_FILE_CHUNK = 4
        const val T_FILE_END = 5
        const val T_CANCEL_BY_SENDER = 6
        const val T_CANCEL_BY_RECEIVER = 7
        const val T_AUDIO = 8
        const val T_PING = 9

        private const val MAX_FRAME = 2 * 1024 * 1024
        private const val CHUNK = 32 * 1024
        private val LABEL = "firefly-hs-1".toByteArray(Charsets.UTF_8)
    }

    @Volatile
    var peerId: String = ""
        private set

    @Volatile
    var peerKey: ByteArray = ByteArray(0)
        private set

    private val input = DataInputStream(BufferedInputStream(socket.getInputStream(), 64 * 1024))
    private val output = DataOutputStream(BufferedOutputStream(socket.getOutputStream(), 64 * 1024))
    private val writeLock = Any()
    private val closed = AtomicBoolean(false)

    @Volatile
    private var localClose = false
    private lateinit var sendKey: SecretKeySpec
    private lateinit var recvKey: SecretKeySpec
    private var sendCtr = 0L
    private var recvCtr = 0L

    fun start() {
        pool.execute { runLink() }
    }

    fun disconnect() {
        localClose = true
        close("local")
    }

    fun close(reason: String) {
        if (!closed.compareAndSet(false, true)) return
        try {
            socket.close()
        } catch (_: Exception) {
        }
        failAllTransfers()
        listener.onClosed(this, if (localClose) "local" else reason)
    }

    private fun runLink() {
        var reason = "remote"
        try {
            socket.tcpNoDelay = true
            socket.keepAlive = true
            socket.soTimeout = 15_000
            handshake()
            socket.soTimeout = 35_000
            listener.onReady(this)
            pool.execute { pingLoop() }
            readLoop()
        } catch (e: Exception) {
            reason = e.message ?: e.javaClass.simpleName
        } finally {
            close(reason)
        }
    }

    private fun pingLoop() {
        try {
            while (!closed.get()) {
                Thread.sleep(10_000)
                if (closed.get()) break
                send(T_PING, ByteArray(0))
            }
        } catch (e: Exception) {
            close(e.message ?: "ping failed")
        }
    }

    private fun hmac(key: ByteArray, data: ByteArray): ByteArray {
        val m = Mac.getInstance("HmacSHA256")
        m.init(SecretKeySpec(key, "HmacSHA256"))
        return m.doFinal(data)
    }

    private fun nonce(counter: Long): ByteArray =
        ByteBuffer.allocate(12).putInt(0).putLong(counter).array()

    private fun seal(type: Int, plain: ByteArray): ByteArray {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, sendKey, GCMParameterSpec(128, nonce(sendCtr++)))
        c.updateAAD(byteArrayOf(type.toByte()))
        return c.doFinal(plain)
    }

    private fun open(type: Int, body: ByteArray): ByteArray {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, recvKey, GCMParameterSpec(128, nonce(recvCtr++)))
        c.updateAAD(byteArrayOf(type.toByte()))
        return c.doFinal(body)
    }

    private fun writeRaw(type: Int, body: ByteArray) {
        output.writeInt(1 + body.size)
        output.writeByte(type)
        output.write(body)
        output.flush()
    }

    private fun readFrame(): Pair<Int, ByteArray> {
        val len = input.readInt()
        if (len < 1 || len > MAX_FRAME) throw IOException("bad frame length")
        val type = input.readUnsignedByte()
        val body = ByteArray(len - 1)
        input.readFully(body)
        return Pair(type, body)
    }

    fun send(type: Int, plain: ByteArray) {
        synchronized(writeLock) { writeRaw(type, seal(type, plain)) }
    }

    private fun handshake() {
        val gen = KeyPairGenerator.getInstance("EC")
        gen.initialize(ECGenParameterSpec("secp256r1"))
        val eph = gen.generateKeyPair()
        val nonceBytes = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val mine = eph.public.encoded + nonceBytes
        synchronized(writeLock) { writeRaw(T_PLAIN, mine) }

        val (t, theirs) = readFrame()
        if (t != T_PLAIN || theirs.size < 32 || theirs.size > 256) throw IOException("not a Firefly peer")
        val theirPub = KeyFactory.getInstance("EC")
            .generatePublic(X509EncodedKeySpec(theirs.copyOfRange(0, theirs.size - 16)))

        val ka = KeyAgreement.getInstance("ECDH")
        ka.init(eph.private)
        ka.doPhase(theirPub, true)
        val secret = ka.generateSecret()

        val first = if (isInitiator) mine else theirs
        val second = if (isInitiator) theirs else mine
        val transcript = MessageDigest.getInstance("SHA-256").digest(LABEL + first + second)
        val prk = hmac(transcript, secret)
        val c2s = hmac(prk, "firefly c2s".toByteArray(Charsets.UTF_8) + byteArrayOf(1))
        val s2c = hmac(prk, "firefly s2c".toByteArray(Charsets.UTF_8) + byteArrayOf(1))
        sendKey = SecretKeySpec(if (isInitiator) c2s else s2c, "AES")
        recvKey = SecretKeySpec(if (isInitiator) s2c else c2s, "AES")

        val myRole: Byte = if (isInitiator) 'I'.code.toByte() else 'R'.code.toByte()
        val theirRole: Byte = if (isInitiator) 'R'.code.toByte() else 'I'.code.toByte()
        val myPub = Identity.publicKey()
        val sig = Identity.sign(transcript + byteArrayOf(myRole))
        send(
            T_AUTH,
            ByteBuffer.allocate(2 + myPub.size + sig.size).putShort(myPub.size.toShort()).put(myPub)
                .put(sig).array()
        )

        val (at, abody) = readFrame()
        if (at != T_AUTH) throw IOException("authentication expected")
        val plain = open(at, abody)
        val bb = ByteBuffer.wrap(plain)
        val pl = bb.short.toInt() and 0xFFFF
        if (pl <= 0 || pl > bb.remaining()) throw IOException("bad identity key")
        val pub = ByteArray(pl)
        bb.get(pub)
        val psig = ByteArray(bb.remaining())
        bb.get(psig)
        if (!Identity.verify(pub, transcript + byteArrayOf(theirRole), psig)) {
            throw SecurityException("peer authentication failed")
        }
        val id = Identity.idOf(pub)
        if (id == Identity.idOf(myPub)) throw IOException("connected to self")
        peerKey = pub
        peerId = id
    }

    private fun readLoop() {
        while (!closed.get()) {
            val (type, body) = readFrame()
            if (type == T_PLAIN) throw IOException("unexpected plaintext frame")
            val plain = open(type, body)
            when (type) {
                T_APP -> listener.onApp(this, String(plain, Charsets.UTF_8))
                T_AUDIO -> listener.onAudio(this, plain)
                T_FILE_HEADER -> onFileHeader(plain)
                T_FILE_CHUNK -> onFileChunk(plain)
                T_FILE_END -> onFileEnd(plain)
                T_CANCEL_BY_SENDER -> onCancelBySender(plain)
                T_CANCEL_BY_RECEIVER -> onCancelByReceiver(plain)
                T_PING -> Unit
                else -> Unit
            }
        }
    }

    private class Outgoing(val ch: Int) {
        val cancel = AtomicBoolean(false)
    }

    private val outgoing = ConcurrentHashMap<String, Outgoing>()
    private val nextCh = AtomicInteger(1)

    fun sendFile(tid: String, path: String, meta: String) {
        val ch = nextCh.getAndIncrement()
        val out = Outgoing(ch)
        outgoing[tid] = out
        pool.execute {
            try {
                val f = File(path)
                val total = f.length()
                val header =
                    JSONObject().put("ch", ch).put("size", total).put("meta", JSONObject(meta))
                send(T_FILE_HEADER, header.toString().toByteArray(Charsets.UTF_8))
                val chBytes = ByteBuffer.allocate(4).putInt(ch).array()
                FileInputStream(f).use { ins ->
                    val buf = ByteArray(CHUNK + 4)
                    System.arraycopy(chBytes, 0, buf, 0, 4)
                    var sent = 0L
                    var lastEmit = 0L
                    while (true) {
                        if (out.cancel.get()) {
                            send(T_CANCEL_BY_SENDER, chBytes)
                            listener.onFileFailed(tid, false, "cancelled")
                            return@execute
                        }
                        val n = ins.read(buf, 4, CHUNK)
                        if (n <= 0) break
                        send(T_FILE_CHUNK, buf.copyOf(n + 4))
                        sent += n
                        val now = System.currentTimeMillis()
                        if (now - lastEmit > 120) {
                            lastEmit = now
                            listener.onFileProgress(tid, false, sent, total)
                        }
                    }
                }
                send(T_FILE_END, chBytes)
                listener.onFileProgress(tid, false, total, total)
                listener.onFileSent(tid)
            } catch (e: Exception) {
                listener.onFileFailed(
                    tid,
                    false,
                    if (closed.get()) "link" else (e.message ?: "error")
                )
            } finally {
                outgoing.remove(tid)
            }
        }
    }

    private class Incoming(
        val ch: Int,
        val tid: String,
        val file: File,
        val out: FileOutputStream,
        val size: Long,
        val meta: String,
    ) {
        var got = 0L
        var lastEmit = 0L
    }

    private val incoming = ConcurrentHashMap<Int, Incoming>()

    private fun safeName(n: String): String {
        val base = File(n).name.replace(Regex("[\\\\/:*?\"<>|\u0000]"), "_").take(120)
        return if (base.isBlank()) "file" else base
    }

    private fun onFileHeader(plain: ByteArray) {
        val j = JSONObject(String(plain, Charsets.UTF_8))
        val ch = j.getInt("ch")
        val size = j.getLong("size")
        val meta = j.getJSONObject("meta")
        if (incoming.size >= 16 || size < 0) throw IOException("too many transfers")
        val id = meta.optString("id", "x").replace(Regex("[^A-Za-z0-9_-]"), "_").take(64)
        val name = safeName(meta.optString("name", "file"))
        mediaDir.mkdirs()
        val file = File(mediaDir, "$id-$name")
        if (file.exists()) file.delete()
        val tid = "in-$peerId-$ch"
        incoming[ch] = Incoming(ch, tid, file, FileOutputStream(file), size, meta.toString())
        listener.onFileStart(this, tid, meta.toString())
    }

    private fun onFileChunk(plain: ByteArray) {
        if (plain.size < 4) return
        val ch = ByteBuffer.wrap(plain, 0, 4).int
        val f = incoming[ch] ?: return
        val n = plain.size - 4
        f.out.write(plain, 4, n)
        f.got += n
        if (f.got > f.size) {
            abortIncoming(f, "overflow")
            return
        }
        val now = System.currentTimeMillis()
        if (now - f.lastEmit > 120) {
            f.lastEmit = now
            listener.onFileProgress(f.tid, true, f.got, f.size)
        }
    }

    private fun onFileEnd(plain: ByteArray) {
        val ch = ByteBuffer.wrap(plain).int
        val f = incoming.remove(ch) ?: return
        try {
            f.out.close()
        } catch (_: Exception) {
        }
        if (f.got != f.size) {
            f.file.delete()
            listener.onFileFailed(f.tid, true, "incomplete")
            return
        }
        listener.onFileProgress(f.tid, true, f.got, f.size)
        listener.onFileDone(f.tid, f.file.absolutePath, f.meta)
    }

    private fun abortIncoming(f: Incoming, reason: String) {
        incoming.remove(f.ch)
        try {
            f.out.close()
        } catch (_: Exception) {
        }
        f.file.delete()
        listener.onFileFailed(f.tid, true, reason)
    }

    private fun onCancelBySender(plain: ByteArray) {
        val ch = ByteBuffer.wrap(plain).int
        incoming[ch]?.let { abortIncoming(it, "cancelled") }
    }

    private fun onCancelByReceiver(plain: ByteArray) {
        val ch = ByteBuffer.wrap(plain).int
        outgoing.values.firstOrNull { it.ch == ch }?.cancel?.set(true)
    }

    fun cancelTransfer(tid: String): Boolean {
        outgoing[tid]?.let {
            it.cancel.set(true)
            return true
        }
        val inc = incoming.values.firstOrNull { it.tid == tid } ?: return false
        try {
            send(T_CANCEL_BY_RECEIVER, ByteBuffer.allocate(4).putInt(inc.ch).array())
        } catch (_: Exception) {
        }
        abortIncoming(inc, "cancelled")
        return true
    }

    private fun failAllTransfers() {
        outgoing.values.forEach { it.cancel.set(true) }
        for (f in incoming.values.toList()) abortIncoming(f, "link")
    }
}
