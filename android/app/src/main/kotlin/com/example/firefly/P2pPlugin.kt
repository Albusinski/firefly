package com.example.firefly

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.util.Base64
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors


class P2pPlugin(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, SecureLink.Listener {

    private val ctx: Context = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()
    private val mediaDir = File(ctx.filesDir, "media_cache")
    private val links = ConcurrentHashMap<String, SecureLink>()
    private var sink: EventChannel.EventSink? = null

    private var audio: CallAudio? = null
    private var callPeer: String? = null

    private val haptics = Haptics(ctx)
    private val wifi = WifiDirectController(ctx, ::emit, ::acceptSocket)

    private var pendingEvent: Map<String, Any?>? = null

    private val actionReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            when (i.action) {
                Notifications.declineAction(ctx) -> deliver(
                    mapOf(
                        "type" to "notificationAction",
                        "action" to "declineCall"
                    )
                )

                Notifications.hangupAction(ctx) -> deliver(
                    mapOf(
                        "type" to "notificationAction",
                        "action" to "hangUp"
                    )
                )
            }
        }
    }

    private val deviceModel: String
        get() {
            val maker = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
            val model = Build.MODEL
            return if (model.startsWith(
                    Build.MANUFACTURER,
                    ignoreCase = true
                )
            ) model else "$maker $model"
        }

    init {
        MethodChannel(messenger, "firefly/p2p").setMethodCallHandler(this)
        EventChannel(messenger, "firefly/p2p/events").setStreamHandler(this)
        val f = IntentFilter().apply {
            addAction(Notifications.declineAction(ctx))
            addAction(Notifications.hangupAction(ctx))
        }
        ContextCompat.registerReceiver(ctx, actionReceiver, f, ContextCompat.RECEIVER_NOT_EXPORTED)
        Notifications.ensureChannels(ctx)
    }

    fun dispose() {
        stopCall()
        links.values.forEach { it.disconnect() }
        wifi.dispose()
        haptics.stop()
        try {
            ctx.unregisterReceiver(actionReceiver)
        } catch (_: Exception) {
        }
        Notifications.cancelAll(ctx)
        KeepAliveService.stop(ctx)
        pool.shutdown()
    }

    fun handleIntent(intent: Intent?) {
        val action = intent?.action ?: return
        val conv = intent.getStringExtra(Notifications.EXTRA_CONV)
        when (action) {
            Notifications.ACTION_OPEN_CHAT -> deliver(
                mapOf(
                    "type" to "notificationTap",
                    "target" to "chat",
                    "convId" to conv
                )
            )

            Notifications.ACTION_OPEN_CALL -> {
                showOverLockscreen(true)
                deliver(mapOf("type" to "notificationTap", "target" to "call"))
            }

            Notifications.ACTION_ACCEPT_CALL -> {
                showOverLockscreen(true)
                deliver(mapOf("type" to "notificationAction", "action" to "acceptCall"))
            }

            else -> return
        }
        intent.action = null
    }

    private fun showOverLockscreen(on: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            activity.setShowWhenLocked(on)
            activity.setTurnScreenOn(on)
        }
    }

    private fun deliver(map: Map<String, Any?>) {
        if (sink != null) emit(map) else pendingEvent = map
    }

    private fun updateService() {
        if (links.isEmpty()) {
            KeepAliveService.stop(ctx)
            return
        }
        val n = links.size
        val text = when {
            audio != null -> "In a voice call"
            n == 1 -> "Connected to 1 device"
            else -> "Connected to $n devices"
        }
        try {
            KeepAliveService.start(ctx, text, audio != null)
        } catch (e: Exception) {
            Log.w("FireflyP2P", "keep-alive service not started", e)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        pendingEvent?.let {
            pendingEvent = null
            emit(it)
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun emit(map: Map<String, Any?>) {
        main.post { sink?.success(map) }
    }

    private fun acceptSocket(socket: Socket, initiator: Boolean) {
        SecureLink(socket, initiator, mediaDir, pool, this).start()
    }

    private fun wifiEnabled(): Boolean =
        (ctx.getSystemService(Context.WIFI_SERVICE) as WifiManager).isWifiEnabled

    private fun b64(b: ByteArray) = Base64.encodeToString(b, Base64.NO_WRAP)

    override fun onReady(link: SecureLink) {
        val old = links.put(link.peerId, link)
        if (old != null && old !== link) old.close("replaced")
        emit(
            mapOf(
                "type" to "linkUp",
                "peerId" to link.peerId,
                "publicKey" to b64(link.peerKey),
                "initiator" to link.isInitiator
            )
        )
        main.post { updateService() }
    }

    override fun onApp(link: SecureLink, json: String) {
        emit(mapOf("type" to "frame", "peerId" to link.peerId, "data" to json))
    }

    override fun onAudio(link: SecureLink, pcm: ByteArray) {
        if (callPeer == link.peerId) audio?.play(pcm)
    }

    override fun onFileStart(link: SecureLink, transferId: String, meta: String) {
        emit(
            mapOf(
                "type" to "fileStart",
                "transferId" to transferId,
                "peerId" to link.peerId,
                "meta" to meta
            )
        )
    }

    override fun onFileProgress(transferId: String, incoming: Boolean, bytes: Long, total: Long) {
        emit(
            mapOf(
                "type" to "fileProgress",
                "transferId" to transferId,
                "incoming" to incoming,
                "bytes" to bytes,
                "total" to total
            )
        )
    }

    override fun onFileDone(transferId: String, path: String, meta: String) {
        emit(
            mapOf(
                "type" to "fileDone",
                "transferId" to transferId,
                "path" to path,
                "meta" to meta
            )
        )
    }

    override fun onFileSent(transferId: String) {
        emit(mapOf("type" to "fileSent", "transferId" to transferId))
    }

    override fun onFileFailed(transferId: String, incoming: Boolean, reason: String) {
        emit(
            mapOf(
                "type" to "fileFailed",
                "transferId" to transferId,
                "incoming" to incoming,
                "reason" to reason
            )
        )
    }

    override fun onClosed(link: SecureLink, reason: String) {
        if (link.isInitiator) wifi.clientSocketClosed()
        if (link.peerId.isEmpty()) {
            if (link.isInitiator && reason != "local") {
                emit(
                    mapOf(
                        "type" to "connection",
                        "state" to "failed",
                        "message" to "Secure handshake failed: $reason"
                    )
                )
            }
            return
        }
        if (links.remove(link.peerId, link)) {
            if (callPeer == link.peerId) stopCall()
            emit(mapOf("type" to "linkDown", "peerId" to link.peerId, "reason" to reason))
            main.post { updateService() }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "init" -> {
                    Identity.ensure()
                    mediaDir.mkdirs()
                    wifi.start()
                    val pub = Identity.publicKey()
                    result.success(
                        mapOf(
                            "fireflyId" to Identity.idOf(pub),
                            "publicKey" to b64(pub),
                            "deviceName" to Build.MODEL,
                            "mediaDir" to mediaDir.absolutePath,
                            "deviceModel" to deviceModel,
                            "wifiEnabled" to wifiEnabled(),
                            "supported" to wifi.supported,
                            "notificationsEnabled" to Notifications.enabled(ctx),
                        )
                    )
                }

                "setAdvertisement" -> {
                    wifi.setAdvertisement(
                        call.argument<String>("id") ?: "",
                        call.argument<String>("name") ?: "",
                        deviceModel,
                        call.argument<Boolean>("enabled") ?: true,
                    )
                    result.success(null)
                }

                "startDiscovery" -> {
                    wifi.startDiscovery(call.argument<Boolean>("restart") ?: false); result.success(
                        null
                    )
                }

                "stopDiscovery" -> {
                    wifi.stopDiscovery(); result.success(null)
                }

                "connect" -> {
                    wifi.connect(call.argument<String>("address")!!); result.success(null)
                }

                "reconnect" -> {
                    wifi.reconnect(call.argument<String>("address")!!); result.success(null)
                }

                "cancelConnect" -> {
                    wifi.cancelConnect(); result.success(null)
                }

                "disconnectPeer" -> {
                    links[call.argument<String>("peerId")!!]?.disconnect()
                    if (links.size <= 1) wifi.disconnect()
                    result.success(null)
                }

                "disconnectAll" -> {
                    links.values.forEach { it.disconnect() }
                    wifi.disconnect()
                    result.success(null)
                }

                "sendFrame" -> {
                    val link = links[call.argument<String>("peerId")!!]
                    val data = call.argument<String>("data") ?: ""
                    if (link == null) {
                        result.success(false)
                    } else {
                        pool.execute {
                            val ok = try {
                                link.send(SecureLink.T_APP, data.toByteArray(Charsets.UTF_8))
                                true
                            } catch (e: Exception) {
                                false
                            }
                            main.post { result.success(ok) }
                        }
                    }
                }

                "sendFile" -> {
                    val link = links[call.argument<String>("peerId")!!]
                    if (link == null) {
                        result.success(false)
                    } else {
                        link.sendFile(
                            call.argument<String>("transferId")!!,
                            call.argument<String>("path")!!,
                            call.argument<String>("meta")!!
                        )
                        result.success(true)
                    }
                }

                "cancelTransfer" -> {
                    val id = call.argument<String>("transferId")!!
                    result.success(links.values.any { it.cancelTransfer(id) })
                }

                "exportFile" -> {
                    val path = call.argument<String>("path")!!
                    val name = call.argument<String>("name")!!
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    pool.execute {
                        try {
                            val uri = export(path, name, mime)
                            main.post { result.success(uri) }
                        } catch (e: Exception) {
                            main.post { result.error("EXPORT", e.message, null) }
                        }
                    }
                }

                "openFile" -> {
                    openFile(
                        call.argument<String>("path")!!,
                        call.argument<String>("mime")!!
                    ); result.success(null)
                }

                "openUri" -> {
                    openUri(
                        call.argument<String>("uri")!!,
                        call.argument<String>("mime")!!
                    ); result.success(null)
                }

                "openWifiSettings" -> {
                    activity.startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                    result.success(null)
                }

                "callStart" -> {
                    val peer = call.argument<String>("peerId")!!
                    val link = links[peer] ?: throw IllegalStateException("Not connected")
                    stopCall()
                    val a = CallAudio(ctx) { pcm -> link.send(SecureLink.T_AUDIO, pcm) }
                    a.start()
                    audio = a
                    callPeer = peer
                    updateService()
                    result.success(null)
                }

                "callStop" -> {
                    stopCall(); result.success(null)
                }

                "haptic" -> result.success(
                    haptics.perform(
                        call.argument<String>("kind") ?: "click",
                        call.argument<Boolean>("force") ?: false
                    )
                )

                "hapticStop" -> {
                    haptics.stop(); result.success(null)
                }

                "hapticSupported" -> result.success(
                    mapOf(
                        "hasMotor" to haptics.hasMotor,
                        "systemTouchFeedback" to haptics.systemTouchFeedback
                    )
                )

                "notifyMessage" -> {
                    Notifications.message(
                        ctx,
                        call.argument<String>("convId")!!,
                        call.argument<String>("title") ?: "Firefly",
                        call.argument<Boolean>("isGroup") ?: false,
                        call.argument<String>("msgId")!!,
                        call.argument<String>("sender") ?: "",
                        call.argument<String>("text") ?: "",
                        (call.argument<Number>("time") ?: System.currentTimeMillis()).toLong(),
                    )
                    result.success(null)
                }

                "notifyCall" -> {
                    Notifications.incomingCall(
                        ctx,
                        call.argument<String>("peerId")!!,
                        call.argument<String>("name") ?: "Unknown"
                    )
                    result.success(null)
                }

                "cancelNotification" -> {
                    Notifications.cancelConversation(
                        ctx,
                        call.argument<String>("convId")!!
                    ); result.success(null)
                }

                "cancelCallNotification" -> {
                    Notifications.cancelCall(ctx); result.success(null)
                }

                "notificationsEnabled" -> result.success(Notifications.enabled(ctx))
                "openNotificationSettings" -> {
                    activity.startActivity(
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(
                            Settings.EXTRA_APP_PACKAGE,
                            ctx.packageName
                        )
                    )
                    result.success(null)
                }

                "openLocationSettings" -> {
                    activity.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                    result.success(null)
                }

                "callMuted" -> {
                    audio?.muted = call.argument<Boolean>("muted") ?: false; result.success(null)
                }

                "callSpeaker" -> {
                    audio?.setSpeaker(call.argument<Boolean>("on") ?: false); result.success(null)
                }

                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("P2P", e.message, null)
        }
    }

    private fun stopCall() {
        val wasInCall = audio != null
        audio?.stop()
        audio = null
        callPeer = null
        haptics.stop()
        main.post {
            showOverLockscreen(false)
            if (wasInCall) updateService()
        }
    }


    private fun export(path: String, name: String, mime: String): String {
        val src = File(path)
        if (!src.exists()) throw IOException("File is no longer available")
        if (Build.VERSION.SDK_INT < 29) throw UnsupportedOperationException("Saving needs Android 10 or newer")
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/Firefly")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val resolver = ctx.contentResolver
        val uri =
            resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: throw IOException(
                "Could not create the file in Downloads"
            )
        resolver.openOutputStream(uri)!!.use { out -> src.inputStream().use { it.copyTo(out) } }
        values.clear()
        values.put(MediaStore.MediaColumns.IS_PENDING, 0)
        resolver.update(uri, values, null, null)
        return uri.toString()
    }

    private fun openFile(path: String, mime: String) {
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", File(path))
        val intent = Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        activity.startActivity(Intent.createChooser(intent, null))
    }

    private fun openUri(uri: String, mime: String) {
        val intent = Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse(uri), mime)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        activity.startActivity(Intent.createChooser(intent, null))
    }
}