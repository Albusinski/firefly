package com.example.firefly

import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.location.LocationManager
import android.net.wifi.WpsInfo
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pDevice
import android.net.wifi.p2p.WifiP2pInfo
import android.net.wifi.p2p.WifiP2pManager
import android.net.wifi.p2p.nsd.WifiP2pDnsSdServiceInfo
import android.net.wifi.p2p.nsd.WifiP2pDnsSdServiceRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket

@SuppressLint("MissingPermission")
class WifiDirectController(
    private val ctx: Context,
    private val emit: (Map<String, Any?>) -> Unit,
    private val onSocket: (Socket, Boolean) -> Unit,
) {
    companion object {
        const val PORT = 48988
        const val SERVICE_TYPE = "_firefly._tcp"
        private const val TAG = "FireflyP2P"

        private const val OP_TIMEOUT_MS = 10_000L
        private const val CONNECT_TIMEOUT_MS = 40_000L
        private const val RECONNECT_SCAN_TIMEOUT_MS = 15_000L
        private const val PEER_COALESCE_MS = 150L
        private const val SERVICE_SEEN_MS = 20_000L
    }

    private val main = Handler(Looper.getMainLooper())
    private val manager = ctx.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
    private var channel: WifiP2pManager.Channel? = null
    private var receiver: BroadcastReceiver? = null

    private class Op(
        val name: String,
        val start: (done: (Boolean) -> Unit) -> Unit,
        val onDone: (Boolean) -> Unit
    )

    private val queue = ArrayDeque<Op>()
    private var current: Op? = null
    private var watchdog: Runnable? = null
    private var lastFailure = WifiP2pManager.ERROR

    private fun enqueue(
        name: String, onDone: (Boolean) -> Unit = {}, start: (done: (Boolean) -> Unit) -> Unit
    ) {
        queue.addLast(Op(name, start, onDone))
        pump()
    }

    private fun pump() {
        if (current != null) return
        val op = queue.removeFirstOrNull() ?: return
        current = op
        var finished = false
        lateinit var wd: Runnable
        val finish: (Boolean) -> Unit = { ok ->
            if (!finished) {
                finished = true
                main.removeCallbacks(wd)
                current = null
                try {
                    op.onDone(ok)
                } catch (e: Exception) {
                    Log.w(TAG, "${op.name} handler failed", e)
                }
                pump()
            }
        }
        wd = Runnable {
            Log.w(TAG, "${op.name} timed out")
            finish(false)
        }
        main.postDelayed(wd, OP_TIMEOUT_MS)
        try {
            op.start(finish)
        } catch (e: SecurityException) {
            emit(
                mapOf(
                    "type" to "connection",
                    "state" to "failed",
                    "message" to "Nearby devices permission is missing"
                )
            )
            finish(false)
        } catch (e: Exception) {
            Log.w(TAG, "${op.name} threw", e)
            finish(false)
        }
    }

    private fun listener(done: (Boolean) -> Unit, tag: String) =
        object : WifiP2pManager.ActionListener {
            override fun onSuccess() = done(true)
            override fun onFailure(reason: Int) {
                lastFailure = reason
                Log.w(TAG, "$tag failed: $reason")
                done(false)
            }
        }

    private fun reasonText(r: Int) = when (r) {
        WifiP2pManager.P2P_UNSUPPORTED -> "Wi-Fi Direct is not supported on this device"
        WifiP2pManager.BUSY -> "Wi-Fi Direct is busy. Try again in a moment"
        else -> "Wi-Fi Direct error ($r)"
    }

    private val devices = LinkedHashMap<String, WifiP2pDevice>()
    private val txt = HashMap<String, Map<String, String>>()
    private val serviceSeen = HashMap<String, Long>()
    private var lastPeersSignature = ""
    private var peerRequestPending = false

    private var uiWantsDiscovery = false
    private var wantDiscovery = false
    private var discoveryRunning = false
    private var serviceRequestReady = false
    private var useServices = true
    private var restartDelayMs = 1_000L
    private val restartRunnable = Runnable { ensureDiscovery() }

    private var connecting = false
    private var connectTarget: String? = null
    private var sawInvited = false
    private var connectTimeout: Runnable? = null
    private var pendingReconnect: String? = null
    private var reconnectTimeout: Runnable? = null
    private var groupAnnounced = false

    private var advert: AdvertSpec? = null

    private class AdvertSpec(
        val id: String, val name: String, val model: String, val enabled: Boolean
    )

    private var server: ServerSocket? = null

    @Volatile
    private var clientConnecting = false

    @Volatile
    private var hasClientSocket = false

    val supported: Boolean get() = manager != null

    fun start() {
        if (manager == null || channel != null) return
        initChannel()
        val filter = IntentFilter().apply {
            addAction(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_DISCOVERY_CHANGED_ACTION)
        }
        val r = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                when (i.action) {
                    WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION -> {
                        val on = i.getIntExtra(
                            WifiP2pManager.EXTRA_WIFI_STATE, -1
                        ) == WifiP2pManager.WIFI_P2P_STATE_ENABLED
                        emit(mapOf("type" to "wifiState", "enabled" to on))
                        if (on) {
                            serviceRequestReady = false
                            discoveryRunning = false
                            applyAdvertisement()
                            ensureDiscovery()
                        }
                    }

                    WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION -> requestPeersSoon()
                    WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION -> refreshConnectionInfo()
                    WifiP2pManager.WIFI_P2P_DISCOVERY_CHANGED_ACTION -> {
                        val st = i.getIntExtra(WifiP2pManager.EXTRA_DISCOVERY_STATE, -1)
                        if (st == WifiP2pManager.WIFI_P2P_DISCOVERY_STARTED) {
                            discoveryRunning = true
                            restartDelayMs = 1_000L
                        } else if (st == WifiP2pManager.WIFI_P2P_DISCOVERY_STOPPED) {
                            discoveryRunning = false
                            if (wantDiscovery && !connecting) scheduleRestart()
                        }
                    }

                    WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION -> {
                        val d: WifiP2pDevice? = if (Build.VERSION.SDK_INT >= 33) {
                            i.getParcelableExtra(
                                WifiP2pManager.EXTRA_WIFI_P2P_DEVICE, WifiP2pDevice::class.java
                            )
                        } else {
                            @Suppress("DEPRECATION") i.getParcelableExtra(WifiP2pManager.EXTRA_WIFI_P2P_DEVICE)
                        }
                        if (d != null) emit(mapOf("type" to "thisDevice", "name" to d.deviceName))
                    }
                }
            }
        }
        receiver = r
        ContextCompat.registerReceiver(ctx, r, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        refreshConnectionInfo()
    }

    private fun initChannel() {
        val m = manager ?: return
        val ch = m.initialize(ctx, Looper.getMainLooper()) {
            Log.w(TAG, "channel lost, re-initialising")
            channel = null
            serviceRequestReady = false
            discoveryRunning = false
            queue.clear()
            current = null
            initChannel()
            applyAdvertisement()
            ensureDiscovery()
        }
        channel = ch
        m.setDnsSdResponseListeners(
            ch,
            WifiP2pManager.DnsSdServiceResponseListener { _, _, _ -> },
            WifiP2pManager.DnsSdTxtRecordListener { _, record, device ->
                txt[device.deviceAddress] = record
                devices[device.deviceAddress] = device
                serviceSeen[device.deviceAddress] = System.currentTimeMillis()
                emitPeersSoon()
            })
    }

    fun dispose() {
        wantDiscovery = false
        uiWantsDiscovery = false
        main.removeCallbacksAndMessages(null)
        queue.clear()
        receiver?.let {
            try {
                ctx.unregisterReceiver(it)
            } catch (_: Exception) {
            }
        }
        receiver = null
        val m = manager
        val ch = channel
        if (m != null && ch != null) {
            try {
                m.stopPeerDiscovery(ch, null)
                m.clearServiceRequests(ch, null)
                m.clearLocalServices(ch, null)
                m.removeGroup(ch, null)
            } catch (_: Exception) {
            }
        }
        stopServer()
        channel = null
    }

    fun startDiscovery(restart: Boolean) {
        uiWantsDiscovery = true
        wantDiscovery = true
        emit(mapOf("type" to "discovery", "active" to true))
        checkLocation()
        if (restart) {
            devices.clear()
            txt.clear()
            serviceSeen.clear()
            lastPeersSignature = "\u0000"
            emitPeers()
            val m = manager
            val ch = channel
            if (m != null && ch != null) {
                enqueue("stopPeerDiscovery", onDone = {
                    discoveryRunning = false
                    ensureDiscovery()
                }) { done -> m.stopPeerDiscovery(ch, listener(done, "stopPeerDiscovery")) }
                return
            }
        }
        ensureDiscovery()
    }

    fun stopDiscovery() {
        uiWantsDiscovery = false
        wantDiscovery = false
        main.removeCallbacks(restartRunnable)
        val m = manager
        val ch = channel
        if (m != null && ch != null && !connecting) {
            enqueue("stopPeerDiscovery", onDone = { discoveryRunning = false }) { done ->
                m.stopPeerDiscovery(ch, listener(done, "stopPeerDiscovery"))
            }
            enqueue("clearServiceRequests", onDone = { serviceRequestReady = false }) { done ->
                m.clearServiceRequests(ch, listener(done, "clearServiceRequests"))
            }
        }
        emit(mapOf("type" to "discovery", "active" to false))
    }

    private fun scheduleRestart() {
        main.removeCallbacks(restartRunnable)
        main.postDelayed(restartRunnable, restartDelayMs)
        restartDelayMs = (restartDelayMs * 2).coerceAtMost(15_000L)
    }

    private fun ensureDiscovery() {
        if (!wantDiscovery || connecting || discoveryRunning) return
        if (groupAnnounced) return
        val m = manager ?: return
        val ch = channel ?: return
        if (useServices && !serviceRequestReady) {
            registerServiceRequest(m, ch)
            return
        }
        if (useServices) {
            enqueue("discoverServices", onDone = { ok ->
                if (ok) {
                    discoveryRunning = true
                } else {
                    useServices = false
                    serviceRequestReady = false
                    scheduleRestart()
                }
            }) { done -> m.discoverServices(ch, listener(done, "discoverServices")) }
        } else {
            enqueue("discoverPeers", onDone = { ok ->
                if (ok) discoveryRunning = true else scheduleRestart()
            }) { done -> m.discoverPeers(ch, listener(done, "discoverPeers")) }
        }
    }

    private fun registerServiceRequest(m: WifiP2pManager, ch: WifiP2pManager.Channel) {
        enqueue("registerServiceRequest", onDone = { ok ->
            serviceRequestReady = ok
            if (!ok) useServices = false
            ensureDiscovery()
        }) { done ->
            val add = {
                m.addServiceRequest(
                    ch,
                    WifiP2pDnsSdServiceRequest.newInstance(),
                    listener(done, "addServiceRequest")
                )
            }
            m.clearServiceRequests(ch, object : WifiP2pManager.ActionListener {
                override fun onSuccess() = add()
                override fun onFailure(reason: Int) = add()
            })
        }
    }

    private fun checkLocation() {
        if (Build.VERSION.SDK_INT >= 33) return
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val on = Build.VERSION.SDK_INT < 28 || lm.isLocationEnabled
        emit(mapOf("type" to "discoveryIssue", "issue" to if (on) "" else "location"))
    }

    private fun requestPeersSoon() {
        if (peerRequestPending) return
        peerRequestPending = true
        main.postDelayed({
            peerRequestPending = false
            requestPeersNow()
        }, PEER_COALESCE_MS)
    }

    private fun requestPeersNow() {
        val m = manager ?: return
        val ch = channel ?: return
        try {
            m.requestPeers(ch) { list ->
                val now = System.currentTimeMillis()
                val seen = HashSet<String>()
                list?.deviceList?.forEach {
                    devices[it.deviceAddress] = it
                    seen.add(it.deviceAddress)
                }
                val it = devices.keys.iterator()
                while (it.hasNext()) {
                    val a = it.next()
                    if (a !in seen && now - (serviceSeen[a] ?: 0L) > SERVICE_SEEN_MS) {
                        it.remove()
                        txt.remove(a)
                        serviceSeen.remove(a)
                    }
                }
                emitPeersSoon()
                evaluateConnectProgress()
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "requestPeers denied", e)
        }
    }

    private var emitScheduled = false
    private fun emitPeersSoon() {
        if (emitScheduled) return
        emitScheduled = true
        main.postDelayed({
            emitScheduled = false
            emitPeers()
        }, PEER_COALESCE_MS)
    }

    private fun emitPeers() {
        val list = devices.values.map { d ->
            val t = txt[d.deviceAddress]
            mapOf(
                "address" to d.deviceAddress,
                "name" to d.deviceName,
                "status" to d.status,
                "type" to d.primaryDeviceType,
                "fireflyId" to t?.get("id"),
                "username" to t?.get("name"),
                "model" to t?.get("m"),
            )
        }
        val sig =
            list.joinToString("|") { "${it["address"]}:${it["status"]}:${it["name"]}:${it["fireflyId"]}:${it["username"]}:${it["model"]}" }
        if (sig == lastPeersSignature) return
        lastPeersSignature = sig
        emit(mapOf("type" to "peers", "peers" to list))
    }

    fun setAdvertisement(id: String, name: String, model: String, enabled: Boolean) {
        advert = AdvertSpec(id, name, model, enabled)
        applyAdvertisement()
    }

    private fun applyAdvertisement() {
        val a = advert ?: return
        val m = manager ?: return
        val ch = channel ?: return
        enqueue("advertise") { done ->
            val add = {
                if (!a.enabled) {
                    done(true)
                } else {
                    val info = WifiP2pDnsSdServiceInfo.newInstance(
                        "firefly-" + a.id.take(8), SERVICE_TYPE, mapOf(
                            "id" to a.id,
                            "name" to a.name.take(40),
                            "m" to a.model.take(40),
                            "v" to "1"
                        )
                    )
                    m.addLocalService(ch, info, listener(done, "addLocalService"))
                }
            }
            m.clearLocalServices(ch, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    add()
                }

                override fun onFailure(reason: Int) {
                    add()
                }
            })
        }
    }

    private fun fail(message: String) {
        connecting = false
        connectTarget = null
        cancelConnectTimeout()
        emit(mapOf("type" to "connection", "state" to "failed", "message" to message))
        settleDiscovery()
    }

    private fun settleDiscovery() {
        wantDiscovery = uiWantsDiscovery
        if (wantDiscovery) ensureDiscovery()
    }


    fun reconnect(address: String) {
        val m = manager ?: return fail("Wi-Fi Direct is not supported on this device")
        val ch = channel ?: return fail("Wi-Fi Direct is not ready yet")
        emit(mapOf("type" to "connection", "state" to "connecting"))
        enqueue("connectionInfo") { done ->
            m.requestConnectionInfo(ch) { info ->
                done(true)
                if (info != null && info.groupFormed) onInfo(info) else scanThenConnect(address)
            }
        }
    }


    private fun scanThenConnect(address: String) {
        if (devices.containsKey(address)) {
            connect(address)
            return
        }
        pendingReconnect = address
        wantDiscovery = true
        ensureDiscovery()
        cancelReconnectScan()
        val t = Runnable {
            if (pendingReconnect == address) {
                pendingReconnect = null
                fail("Could not find that device nearby. Open Firefly on it and try again")
            }
        }
        reconnectTimeout = t
        main.postDelayed(t, RECONNECT_SCAN_TIMEOUT_MS)
    }

    private fun cancelReconnectScan() {
        reconnectTimeout?.let { main.removeCallbacks(it) }
        reconnectTimeout = null
    }

    private fun evaluateConnectProgress() {
        pendingReconnect?.let { addr ->
            if (devices.containsKey(addr)) {
                pendingReconnect = null
                cancelReconnectScan()
                connect(addr)
                return
            }
        }
        val target = connectTarget ?: return
        if (!connecting) return
        val status = devices[target]?.status ?: return
        if (status == WifiP2pDevice.INVITED) sawInvited = true
        if (sawInvited && (status == WifiP2pDevice.AVAILABLE || status == WifiP2pDevice.FAILED)) {
            cancelConnect()
            fail("The other device declined or did not respond")
        }
    }

    fun connect(address: String) {
        val m = manager ?: return fail("Wi-Fi Direct is not supported")
        val ch = channel ?: return fail("Wi-Fi Direct is not initialized")

        if (address.isBlank()) {
            return fail("Invalid device address")
        }

        if (connecting) return

        connecting = true
        connectTarget = address
        sawInvited = false
        groupAnnounced = false

        cancelConnectTimeout()
        cancelReconnectScan()
        pendingReconnect = null

        main.removeCallbacks(restartRunnable)

        emit(mapOf("type" to "connection", "state" to "connecting"))

        val config = WifiP2pConfig().apply {
            deviceAddress = address
            wps.setup = WpsInfo.PBC
            groupOwnerIntent = 7
        }

        try {
            m.connect(ch, config, object : WifiP2pManager.ActionListener {

                override fun onSuccess() {
                    Log.d(TAG, "Connect request accepted")
                    armConnectTimeout()
                }

                override fun onFailure(reason: Int) {
                    if (reason == WifiP2pManager.BUSY) {
                        Log.w(TAG, "Wi-Fi Direct busy, connection request rejected")
                    }

                    fail(reasonText(reason))
                }

            })
        } catch (e: SecurityException) {
            fail("Nearby devices permission is missing")
        } catch (e: Exception) {
            Log.e(TAG, "Connect exception", e)
            fail("Connection failed: ${e.message}")
        }
    }


    private fun requestConnection(address: String) {
        val m = manager ?: return fail("Wi-Fi Direct unsupported")
        val ch = channel ?: return fail("Wi-Fi Direct not initialized")

        if (!connecting) return

        val config = WifiP2pConfig().apply {
            deviceAddress = address
            wps.setup = WpsInfo.PBC
            groupOwnerIntent = 7
        }

        m.connect(ch, config, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                armConnectTimeout()
            }

            override fun onFailure(reason: Int) {
                fail(reasonText(reason))
            }
        })
    }


    private fun armConnectTimeout() {
        cancelConnectTimeout()
        val t = Runnable {
            if (connecting) {
                cancelConnect()
                fail("No response from the other device")
            }
        }
        connectTimeout = t
        main.postDelayed(t, CONNECT_TIMEOUT_MS)
    }

    private fun cancelConnectTimeout() {
        connectTimeout?.let { main.removeCallbacks(it) }
        connectTimeout = null
    }

    fun cancelConnect() {
        val wasConnecting = connecting
        connecting = false
        connectTarget = null
        pendingReconnect = null
        cancelConnectTimeout()
        cancelReconnectScan()
        val m = manager ?: return
        val ch = channel ?: return
        enqueue("cancelConnect") { done -> m.cancelConnect(ch, listener(done, "cancelConnect")) }
        if (!wasConnecting) settleDiscovery()
    }

    fun disconnect() {
        connecting = false
        connectTarget = null
        pendingReconnect = null
        cancelConnectTimeout()
        cancelReconnectScan()
        val m = manager ?: return
        val ch = channel ?: return
        enqueue("removeGroup") { done -> m.removeGroup(ch, listener(done, "removeGroup")) }
        stopServer()
        hasClientSocket = false
        groupAnnounced = false
        emit(mapOf("type" to "connection", "state" to "disconnected"))
        settleDiscovery()
    }

    fun clientSocketClosed() {
        hasClientSocket = false
    }

    private fun refreshConnectionInfo() {
        val m = manager ?: return
        val ch = channel ?: return
        try {
            m.requestConnectionInfo(ch) { info -> onInfo(info) }
        } catch (e: SecurityException) {
            Log.w(TAG, "requestConnectionInfo denied", e)
        }
    }

    private fun onInfo(info: WifiP2pInfo?) {
        if (info == null || !info.groupFormed) {
            val had = groupAnnounced
            groupAnnounced = false
            hasClientSocket = false
            stopServer()
            if (had) emit(mapOf("type" to "connection", "state" to "disconnected"))
            return
        }
        connecting = false
        connectTarget = null
        cancelConnectTimeout()
        cancelReconnectScan()
        if (!groupAnnounced) {
            groupAnnounced = true
            emit(mapOf("type" to "connection", "state" to "negotiating"))
        }
        settleDiscovery()
        if (info.isGroupOwner) startServer() else info.groupOwnerAddress?.hostAddress?.let {
            connectOwner(
                it
            )
        }
    }

    @Synchronized
    private fun startServer() {
        if (server != null) return
        val s = try {
            ServerSocket().apply {
                reuseAddress = true
                bind(InetSocketAddress(PORT))
            }
        } catch (e: Exception) {
            Log.w(TAG, "server bind failed", e)
            return
        }
        server = s
        Thread {
            try {
                while (!s.isClosed) onSocket(s.accept(), false)
            } catch (_: Exception) {
            } finally {
                synchronized(this@WifiDirectController) {
                    if (server === s) server = null
                }
            }
        }.apply {
            isDaemon = true
            name = "firefly-accept"
            start()
        }
    }

    @Synchronized
    private fun stopServer() {
        try {
            server?.close()
        } catch (_: Exception) {
        }
        server = null
    }


    private fun connectOwner(host: String) {
        if (hasClientSocket || clientConnecting) return
        clientConnecting = true
        Thread {
            var lastError: Exception? = null
            for (attempt in 0 until 16) {
                if (!groupAnnounced) break
                try {
                    val s = Socket()
                    s.connect(InetSocketAddress(host, PORT), 1_500)
                    hasClientSocket = true
                    clientConnecting = false
                    onSocket(s, true)
                    return@Thread
                } catch (e: Exception) {
                    lastError = e
                    try {
                        Thread.sleep(250)
                    } catch (_: InterruptedException) {
                    }
                }
            }
            clientConnecting = false
            if (groupAnnounced) {
                main.post {
                    fail("Could not reach the other device (${lastError?.message ?: "timeout"})")
                }
            }
        }.apply {
            isDaemon = true
            name = "firefly-connect"
            start()
        }
    }
}