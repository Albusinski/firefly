import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:firefly/core/haptics.dart';
import 'package:firefly/Services/FileTypes.dart';
import 'package:firefly/Services/Format.dart';
import 'package:firefly/data/app_settings.dart';
import 'package:firefly/data/db/database.dart';
import 'package:firefly/data/p2p/p2p_client.dart';
import 'package:firefly/data/providers.dart';
import 'package:firefly/data/StorageService.dart';
import 'package:firefly/Model/models.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/painting.dart' show FileImage, imageCache;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// The app's brain. Owns link lifecycle, the wire protocol, delivery, groups and calls.
///
/// Native (Kotlin) provides the transport: Wi-Fi Direct, TCP, ECDH + AES-GCM, mutual
/// authentication. Everything that reaches [_onFrame] has already been decrypted and
/// authenticated as coming from `peerId` (a FIREFLY ID derived from the peer's key).
class Messenger extends Notifier<MessengerState> {
  late AppDatabase _db;
  late P2pClient _p2p;
  late StorageService _storage;

  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _purgeTimer;
  Timer? _callTimer;
  bool _alive = true;
  final _rng = Random.secure();

  final _transferToMsg = <String, String>{};
  final _inPeer = <String, String>{};
  final _inMeta = <String, Map<String, dynamic>>{};
  final _ignored = <String>{};
  final _addressByPeer = <String, String>{};
  final _reconnectTimers = <String, Timer>{};
  final _reconnectTries = <String, int>{};
  final _userClosed = <String>{};

  ({String address, bool navigate, String? expectedId})? _pending;

  Future<void> _chain = Future<void>.value();

  final _peerByAddress = <String, String>{};
  final _modelByPeer = <String, String>{};
  final _notified = <String>{};
  Timer? _phaseWatchdog;
  String? _activeChat;
  bool _foreground = true;
  int _noticeSeq = 0;
  int _lastStamp = 0;
  String _deviceModel = '';
  bool _callOutgoing = false;
  bool _ringing = false;

  AppSettings get _s => ref.read(settingsProvider);

  int _stamp() {
    final t = nowMs();
    _lastStamp = t > _lastStamp ? t : _lastStamp + 1;
    return _lastStamp;
  }

  @override
  MessengerState build() {
    _db = ref.read(dbProvider);
    _p2p = ref.read(p2pProvider);
    _storage = ref.read(storageProvider);
    ref.onDispose(() {
      _alive = false;
      _sub?.cancel();
      _purgeTimer?.cancel();
      _callTimer?.cancel();
      _phaseWatchdog?.cancel();
      for (final t in _reconnectTimers.values) {
        t.cancel();
      }
    });
    Future<void>.microtask(_boot);
    return const MessengerState();
  }

  void _up(MessengerState Function(MessengerState s) f) {
    if (!_alive) return;
    final before = state.phase;
    state = f(state);
    if (state.phase != before) _syncPhaseWatchdog();
  }

  void _syncPhaseWatchdog() {
    _phaseWatchdog?.cancel();
    final p = state.phase;
    if (p == LinkPhase.connecting || p == LinkPhase.negotiating) {
      _phaseWatchdog = Timer(const Duration(seconds: 60), () {
        if (state.phase == LinkPhase.connecting ||
            state.phase == LinkPhase.negotiating) {
          _pending = null;
          _up((s) =>
              s.copyWith(phase: LinkPhase.failed,
                  phaseMessage: 'The connection timed out'));
        }
      });
    }
  }

  String _newId() {
    final b = List<int>.generate(12, (_) => _rng.nextInt(256));
    return b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<bool> _send(String peerId, Map<String, dynamic> frame) =>
      _p2p.sendFrame(peerId, jsonEncode(frame));

  void _notice(String title, String body, {String? convId}) {
    _up((s) =>
        s.copyWith(notice: AppNotice(
            seq: ++_noticeSeq, title: title, body: body, convId: convId)));
  }

  void clearNotice() => _up((s) => s.copyWith(notice: null));

  void consumeJustConnected() => _up((s) => s.copyWith(justConnected: null));

  void setForeground(bool v) {
    _foreground = v;
    if (v && _activeChat != null) markRead(_activeChat!);
    if (v && state.call.phase == CallPhase.incoming) {
      _p2p.cancelCallNotification().catchError((Object _) {});
      if (!_ringing) {
        _ringing = true;
        Haptics.ring();
      }
    }
  }

  String? takeRoute() {
    final r = state.pendingRoute;
    if (r != null) _up((s) => s.copyWith(pendingRoute: null));
    return r;
  }

  String _preview(MsgKind kind, String body, String? name) {
    switch (kind) {
      case MsgKind.text:
      case MsgKind.call:
        return body;
      case MsgKind.image:
        return 'Photo';
      case MsgKind.video:
        return 'Video';
      case MsgKind.file:
        return name ?? 'File';
    }
  }

  Future<void> _boot() async {
    try {
      await _db.reconcileAfterRestart();
      _sub = _p2p.events().listen(
          _enqueue, onError: (Object e) => _notice('Network error', '$e'));
      final info = await _p2p.init();
      _storage.mediaPath = info['mediaDir'] as String?;
      _deviceModel = info['deviceModel'] as String? ?? '';
      _up((s) =>
          s.copyWith(
            ready: true,
            supported: info['supported'] != false,
            myId: info['fireflyId'] as String? ?? '',
            myKey: info['publicKey'] as String? ?? '',
            deviceName: info['deviceModel'] as String? ?? '',
            wifiEnabled: info['wifiEnabled'] != false,
          ));
      await _loadPeerCaches();
      await refreshAdvertisement();
      unawaited(_storage.purgeExpired());
      _purgeTimer = Timer.periodic(
          const Duration(hours: 12), (_) => _storage.purgeExpired());
    } catch (e) {
      _up((s) => s.copyWith(error: '$e'));
    }
  }


  void _enqueue(Map<String, dynamic> e) {
    _chain = _chain.then((_) => _onEvent(e));
  }

  Future<void> _loadPeerCaches() async {
    final addrs = await _db.prefsWithPrefix('addr:');
    _addressByPeer.addAll(addrs);
    for (final e in addrs.entries) {
      _peerByAddress[e.value] = e.key;
    }
    _modelByPeer.addAll(await _db.prefsWithPrefix('model:'));
  }

  Future<void> refreshAdvertisement() async {
    if (state.myId.isEmpty) return;
    final st = _s;
    try {
      await _p2p.setAdvertisement(id: state.myId,
          name: st.username,
          enabled: st.discoverable && st.username.isNotEmpty);
    } catch (_) {}
  }


  Future<void> _onEvent(Map<String, dynamic> e) async {
    try {
      switch (e['type']) {
        case 'wifiState':
          _up((s) => s.copyWith(wifiEnabled: e['enabled'] == true));
        case 'thisDevice':
          _up((s) =>
              s.copyWith(deviceName: e['name'] as String? ?? s.deviceName));
        case 'discovery':
          _up((s) => s.copyWith(discovering: e['active'] == true));
        case 'peers':
          await _onPeers(e);
        case 'discoveryIssue':
          _up((s) => s.copyWith(discoveryIssue: e['issue'] as String? ?? ''));
        case 'notificationTap':
          _onNotificationTap(e);
        case 'notificationAction':
          await _onNotificationAction(e['action'] as String?);
        case 'connection':
          _onConnection(e);
        case 'linkUp':
          await _onLinkUp(e);
        case 'linkDown':
          await _onLinkDown(e);
        case 'frame':
          await _onFrame(e['peerId'] as String,
              jsonDecode(e['data'] as String) as Map<String, dynamic>);
        case 'fileStart':
          await _onFileStart(e);
        case 'fileProgress':
          _onFileProgress(e);
        case 'fileDone':
          await _onFileDone(e);
        case 'fileSent':
          await _onFileSent(e);
        case 'fileFailed':
          await _onFileFailed(e);
      }
    } catch (err) {
      debugPrint('event ${e['type']} failed: $err');
    }
  }

  String _peersSig = '';
  static final _placeholderName = RegExp(r'^FF-[0-9A-Fa-f]{1,8}$');

  Future<void> _onPeers(Map<String, dynamic> e) async {
    final list = <NearbyPeer>[];
    for (final p in (e['peers'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(p as Map);
      final address = m['address'] as String;
      var fid = m['fireflyId'] as String?;
      var username = m['username'] as String?;
      var model = m['model'] as String?;
      fid ??= _peerByAddress[address];
      if (fid != null) {
        if (fid == state.myId) continue;
        if (username == null || username.isEmpty) {
          final known = (await _db.getContact(fid))?.username;
          if (known != null && !_placeholderName.hasMatch(known))
            username = known;
        }
        if (model == null || model.isEmpty) model = _modelByPeer[fid];
      }
      list.add(NearbyPeer(
        address: address,
        rawName: (m['name'] as String?) ?? '',
        status: (m['status'] as num?)?.toInt() ?? 3,
        fireflyId: fid,
        username: username,
        model: model,
        deviceType: m['type'] as String?,
      ));
    }
    list.sort((a, b) => (b.isFirefly ? 1 : 0) - (a.isFirefly ? 1 : 0));
    final sig = list.map((p) => '${p.address}|${p.status}|${p.fireflyId}|${p
        .username}|${p.model}|${p.rawName}').join(';');
    if (sig == _peersSig) return;
    _peersSig = sig;
    _up((s) => s.copyWith(nearby: list));
  }

  void _onConnection(Map<String, dynamic> e) {
    final st = e['state'] as String?;
    final msg = e['message'] as String?;
    final userOp = _pending != null;
    switch (st) {
      case 'connecting':
        if (userOp) _up((s) => s.copyWith(phase: LinkPhase.connecting));
      case 'negotiating':
        if (userOp) _up((s) =>
            s.copyWith(phase: LinkPhase.negotiating,
                phaseMessage: 'Securing the connection…'));
      case 'failed':
        if (userOp) {
          _pending = null;
          _up((s) =>
              s.copyWith(phase: LinkPhase.failed,
                  phaseMessage: msg ?? 'Could not connect'));
        }
        for (final peer in _reconnectTries.keys.toList()) {
          if (!state.online.contains(peer)) _scheduleReconnect(peer);
        }
      case 'disconnected':
        if (!userOp && (state.phase == LinkPhase.connecting ||
            state.phase == LinkPhase.negotiating)) {
          _up((s) =>
              s.copyWith(phase: LinkPhase.idle,
                  phaseMessage: null,
                  connectingTo: null));
        }
    }
  }

  Future<void> _onLinkUp(Map<String, dynamic> e) async {
    final peerId = e['peerId'] as String;
    final wasOnline = state.online.contains(peerId);
    _reconnectTimers.remove(peerId)?.cancel();
    _reconnectTries.remove(peerId);
    _userClosed.remove(peerId);
    await _db.upsertContact(
        id: peerId, publicKey: e['publicKey'] as String?, lastSeen: nowMs());

    var matched = false;
    var navigate = false;
    final p = _pending;
    if (p != null && (p.expectedId == null || p.expectedId == peerId)) {
      matched = true;
      navigate = p.navigate;
      _pending = null;
      _addressByPeer[peerId] = p.address;
      _peerByAddress[p.address] = peerId;
      await _db.setPref('addr:$peerId', p.address);
    }
    _up((s) =>
        s.copyWith(
          online: {...s.online, peerId},
          phase: matched ? LinkPhase.idle : s.phase,
          phaseMessage: matched ? null : s.phaseMessage,
          connectingTo: matched ? null : s.connectingTo,
          justConnected: navigate ? peerId : s.justConnected,
        ));
    if (!wasOnline) {
      Haptics.click();
      if (!matched && _foreground) {
        final c = await _db.getContact(peerId);
        final name = (c == null || _placeholderName.hasMatch(c.username))
            ? 'A device'
            : c.username;
        _notice('Connected', '$name is connected');
      }
    }
    await _sendHello(peerId);
    await _syncGroupsTo(peerId);
    await _flushOutbox(peerId);
  }

  Future<void> _onLinkDown(Map<String, dynamic> e) async {
    final peerId = e['peerId'] as String;
    final reason = e['reason'] as String? ?? '';
    _up((s) => s.copyWith(online: {...s.online}..remove(peerId)));
    await _db.upsertContact(id: peerId, lastSeen: nowMs());
    await _db.requeueInFlight(peerId);
    if (state.call.phase != CallPhase.idle && state.call.peerId == peerId) {
      await _finishCall(state.call, label: 'Call dropped');
    }
    if (reason != 'local' && !_userClosed.contains(peerId)) _scheduleReconnect(
        peerId);
  }

  Future<void> _scheduleReconnect(String peerId) async {
    if (!_s.autoReconnect) return;
    final addr = _addressByPeer[peerId] ?? await _db.getPref('addr:$peerId');
    if (addr == null) return;
    _addressByPeer[peerId] = addr;
    final tries = _reconnectTries[peerId] ?? 0;
    if (tries >= 3) {
      _reconnectTries.remove(peerId);
      return;
    }
    _reconnectTries[peerId] = tries + 1;
    const delays = [2, 6, 15];
    _reconnectTimers[peerId]?.cancel();
    _reconnectTimers[peerId] = Timer(Duration(seconds: delays[tries]), () {
      if (!state.online.contains(peerId)) _p2p.reconnect(addr).catchError((
          Object _) {});
    });
  }

  Future<void> startDiscovery({bool restart = false}) async {
    _up((s) => s.copyWith(discoveryIssue: ''));
    try {
      await _p2p.startDiscovery(restart: restart);
    } catch (e) {
      _notice('Discovery failed', '$e');
    }
  }

  Future<void> stopDiscovery() async {
    try {
      await _p2p.stopDiscovery();
    } catch (_) {}
  }

  Future<void> connectTo(NearbyPeer p) async {
    final fid = p.fireflyId;
    if (fid != null && state.online.contains(fid)) {
      _up((s) => s.copyWith(justConnected: fid));
      return;
    }
    if (_pending != null) return;
    _pending = (address: p.address, navigate: true, expectedId: fid);
    _up((s) =>
        s.copyWith(phase: LinkPhase.connecting,
            connectingTo: p.displayName,
            phaseMessage: 'Waiting for ${p.displayName} to accept…'));
    try {
      await _p2p.connect(p.address);
    } catch (e) {
      _pending = null;
      _up((s) =>
          s.copyWith(phase: LinkPhase.failed,
              phaseMessage: 'Could not start the connection'));
    }
  }

  Future<void> cancelConnect() async {
    _pending = null;
    _up((s) =>
        s.copyWith(
            phase: LinkPhase.idle, phaseMessage: null, connectingTo: null));
    try {
      await _p2p.cancelConnect();
    } catch (_) {}
  }

  void dismissPhase() {
    _pending = null;
    _up((s) =>
        s.copyWith(
            phase: LinkPhase.idle, phaseMessage: null, connectingTo: null));
  }

  Future<bool> reconnectPeer(String peerId, {bool navigate = false}) async {
    if (_pending != null) return true;
    final addr = _addressByPeer[peerId] ?? await _db.getPref('addr:$peerId');
    if (addr == null) return false;
    _addressByPeer[peerId] = addr;
    _peerByAddress[addr] = peerId;
    _reconnectTries.remove(peerId);
    final c = await _db.getContact(peerId);
    final name = (c == null || _placeholderName.hasMatch(c.username))
        ? 'device'
        : c.username;
    _pending = (address: addr, navigate: navigate, expectedId: peerId);
    _up((s) =>
        s.copyWith(phase: LinkPhase.connecting,
            connectingTo: name,
            phaseMessage: 'Looking for $name…'));
    try {
      await _p2p.reconnect(addr);
      return true;
    } catch (_) {
      _pending = null;
      _up((s) =>
          s.copyWith(phase: LinkPhase.failed,
              phaseMessage: 'Could not start reconnecting'));
      return false;
    }
  }

  Future<void> disconnectPeer(String peerId) async {
    _userClosed.add(peerId);
    await _p2p.disconnectPeer(peerId);
  }

  Future<void> disconnectAll() async {
    _userClosed.addAll(state.online);
    await _p2p.disconnectAll();
  }

  Future<void> openWifiSettings() => _p2p.openWifiSettings();

  Future<void> openLocationSettings() => _p2p.openLocationSettings();

  Future<void> openNotificationSettings() => _p2p.openNotificationSettings();

  Future<void> _sendHello(String peerId) async {
    final st = _s;
    final frame = <String, dynamic>{
      't': 'hello',
      'v': 1,
      'name': st.username,
      'model': _deviceModel,
      'bio': st.shareProfile ? st.bio : '',
      'avatar': '',
    };
    final path = st.avatarPath;
    if (st.shareProfile && path != null && File(path).existsSync())
      frame['avatar'] = base64Encode(await File(path).readAsBytes());
    await _send(peerId, frame);
  }

  Future<void> broadcastHello() async {
    for (final id in state.online) {
      await _sendHello(id);
    }
    await refreshAdvertisement();
  }

  Future<void> _onFrame(String peerId, Map<String, dynamic> m) async {
    switch (m['t']) {
      case 'hello':
        final name = (m['name'] as String? ?? '').trim();
        final av = m['avatar'] as String?;
        Uint8List? bytes;
        if (av != null && av.isNotEmpty && av.length < 400000) {
          try {
            bytes = base64Decode(av);
          } catch (_) {}
        }
        final model = (m['model'] as String?)?.trim() ?? '';
        if (model.isNotEmpty && model.length <= 80) {
          _modelByPeer[peerId] = model;
          await _db.setPref('model:$peerId', model);
        }
        await _db.upsertContact(
          id: peerId,
          username: name.isEmpty ? null : (name.length > 40 ? name.substring(
              0, 40) : name),
          bio: (m['bio'] as String?)?.trim(),
          avatar: bytes,
          clearAvatar: av != null && av.isEmpty,
        );
      case 'msg':
        await _onMsg(peerId, m);
      case 'ack':
        final ids = (m['ids'] as List).cast<String>();
        final s = enumAt(MsgStatus.values, (m['s'] as num).toInt());
        if (s == MsgStatus.delivered || s == MsgStatus.read) await _db
            .raiseStatus(ids, s);
      case 'gsync':
        await _onGroupSync(peerId, m);
      case 'gleave':
        await _onGroupLeave(peerId, m['gid'] as String);
      case 'call_invite' || 'call_accept' || 'call_reject' || 'call_end':
        await _onCall(peerId, m);
    }
  }

  /// Validates an incoming message/file header and stores it. Returns the message id,
  /// or null if it must be dropped (blocked, not a member, duplicate, spoofed sender).
  Future<String?> _ingest(String peerId, Map<String, dynamic> m,
      {required bool isFile}) async {
    final id = m['id'] as String?;
    if (id == null || id.isEmpty || id.length > 64) return null;
    final gid = m['gid'] as String?;
    final me = state.myId;
    final from = (m['from'] as String?) ?? peerId;
    final String conv;
    if (gid != null) {
      final members = await _db.memberIds(gid);
      if (!members.contains(me) || !members.contains(peerId) ||
          !members.contains(from) || from == me) return null;
      conv = gid;
    } else {
      if (from != peerId) return null;
      conv = peerId;
    }
    final contact = await _db.getContact(peerId);
    if (contact?.blocked == true) return null;

    final existing = await _db.getMessage(id);
    if (existing != null) {
      final cs = enumAt(CacheState.values, existing.cacheState);
      if (isFile && (cs == CacheState.failed || cs == CacheState.cancelled ||
          cs == CacheState.transferring)) {
        await _db.setCacheState(id, CacheState.transferring);
        return id;
      }
      return null;
    }

    final kind = enumAt(MsgKind.values, (m['kind'] as num?)?.toInt() ?? 0);
    if (kind == MsgKind.call) return null;
    final body = (m['body'] as String? ?? '');
    final name = (m['name'] as String?);
    final viewing = _foreground && _activeChat == conv;
    if (gid == null) await _db.insertContactIfAbsent(
        peerId, 'FF-${shortId(peerId)}');
    final inserted = await _db.recordMessage(
      MessagesCompanion.insert(
        id: id,
        conversationId: conv,
        senderId: from,
        createdAt: _stamp(),
        body: Value(body.length > 8000 ? body.substring(0, 8000) : body),
        kind: Value(kind.index),
        fileName: Value(name == null ? null : name
            .split('/')
            .last),
        fileSize: Value((m['size'] as num?)?.toInt() ?? 0),
        mime: Value(m['mime'] as String?),
        width: Value((m['w'] as num?)?.toInt() ?? 0),
        height: Value((m['h'] as num?)?.toInt() ?? 0),
        cacheState: Value(
            isFile ? CacheState.transferring.index : CacheState.none.index),
        outgoing: const Value(false),
        status: Value(
            viewing ? MsgStatus.read.index : MsgStatus.delivered.index),
      ),
      unreadInc: viewing ? 0 : 1,
      isGroup: gid != null,
    );
    if (!inserted) return null;
    if (!isFile) await _notifyIncoming(
        conv, from, id, _preview(kind, body, name));
    return id;
  }

  Future<void> _onMsg(String peerId, Map<String, dynamic> m) async {
    final id = await _ingest(peerId, m, isFile: false);
    final from = (m['from'] as String?) ?? peerId;
    if (id == null) {
      final mid = m['id'] as String?;
      if (mid != null && await _db.messageExists(mid)) await _ack(
          from == peerId ? peerId : from, [mid], MsgStatus.delivered);
      return;
    }
    final stored = await _db.getMessage(id);
    final read = stored?.status == MsgStatus.read.index && _s.readReceipts;
    await _ack(from, [id], read ? MsgStatus.read : MsgStatus.delivered);
    final gid = m['gid'] as String?;
    final ttl = (m['ttl'] as num?)?.toInt() ?? 0;
    if (gid != null && ttl > 0) {
      final fwd = {...m, 'ttl': ttl - 1};
      for (final t in await _db.memberIds(gid)) {
        if (t == state.myId || t == peerId || t == from) continue;
        if (state.online.contains(t)) unawaited(_send(t, fwd));
      }
    }
  }

  Future<void> _ack(String to, List<String> ids, MsgStatus s) async {
    if (state.online.contains(to)) await _send(
        to, {'t': 'ack', 'ids': ids, 's': s.index});
  }

  Future<void> _notifyIncoming(String convId, String fromId, String msgId,
      String preview) async {
    if (!_notified.add(msgId)) return;
    if (_notified.length > 400) _notified.remove(_notified.first);
    final conv = await _db.getConversation(convId);
    if (conv == null || conv.muted) return;
    if (_foreground && _activeChat == convId) return;
    final contact = await _db.getContact(fromId);
    final sender = (contact == null ||
        _placeholderName.hasMatch(contact.username)) ? 'New message' : contact
        .username;
    final title = conv.isGroup ? conv.title : sender;
    final st = _s;
    if (_foreground) {
      Haptics.message();
      if (st.banners) _notice(
          title, conv.isGroup ? '$sender: $preview' : preview, convId: convId);
    } else if (st.systemNotifications) {
      try {
        await _p2p.notifyMessage(
          convId: convId,
          title: title,
          isGroup: conv.isGroup,
          msgId: msgId,
          sender: sender,
          text: st.notificationPreviews ? preview : 'New message',
          time: nowMs(),
        );
      } catch (e) {
        debugPrint('notification failed: $e');
      }
    }
  }

  void _onNotificationTap(Map<String, dynamic> e) {
    final target = e['target'] as String?;
    final conv = e['convId'] as String?;
    if (target == 'chat' && conv != null) {
      _up((s) => s.copyWith(pendingRoute: '/chat/$conv'));
    } else if (target == 'call' && state.call.phase != CallPhase.idle) {
      _up((s) => s.copyWith(pendingRoute: '/call'));
    }
  }

  Future<void> _onNotificationAction(String? action) async {
    switch (action) {
      case 'acceptCall':
        await acceptCall();
        _up((s) => s.copyWith(pendingRoute: '/call'));
      case 'declineCall':
        await rejectCall();
      case 'hangUp':
        await endCall();
    }
  }


  void openChat(String id) {
    _activeChat = id;
    markRead(id);
  }

  void closeChat(String id) {
    if (_activeChat == id) _activeChat = null;
  }

  Future<void> markRead(String convId) async {
    _p2p.cancelNotification(convId).catchError((Object _) {});
    final ids = await _db.markIncomingRead(convId);
    if (ids.isEmpty) return;
    final conv = await _db.getConversation(convId);
    if (conv != null && !conv.isGroup && _s.readReceipts) {
      await _ack(convId, ids, MsgStatus.read);
    }
  }

  Future<void> openDirect(String peerId) async {
    await _db.insertContactIfAbsent(peerId, 'FF-${shortId(peerId)}');
    await _db.ensureConversation(peerId);
  }

  Future<void> sendText(String convId, String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    final id = _newId();
    final isGroup = (await _db.getConversation(convId))?.isGroup ?? false;
    if (!isGroup) await _db.insertContactIfAbsent(
        convId, 'FF-${shortId(convId)}');
    await _db.recordMessage(
      MessagesCompanion.insert(
        id: id,
        conversationId: convId,
        senderId: state.myId,
        createdAt: _stamp(),
        body: Value(t),
        outgoing: const Value(true),
        status: Value(MsgStatus.queued.index),
      ),
      unreadInc: 0,
      isGroup: isGroup,
    );
    await _deliver(id);
  }

  Future<void> sendFiles(String convId, List<PickedFile> files) async {
    for (final f in files) {
      try {
        final id = _newId();
        final kind = f.forceFile ? MsgKind.file : kindForName(f.name);
        final imp = await _storage.importFile(f.path, f.name, id);
        var w = 0,
            h = 0;
        if (kind == MsgKind.image) (w, h) = await _imageSize(imp.path);
        final isGroup = (await _db.getConversation(convId))?.isGroup ?? false;
        if (!isGroup) await _db.insertContactIfAbsent(
            convId, 'FF-${shortId(convId)}');
        await _db.recordMessage(
          MessagesCompanion.insert(
            id: id,
            conversationId: convId,
            senderId: state.myId,
            createdAt: _stamp(),
            kind: Value(kind.index),
            fileName: Value(f.name),
            fileSize: Value(imp.size),
            mime: Value(mimeForName(f.name)),
            width: Value(w),
            height: Value(h),
            localPath: Value(imp.path),
            cacheState: Value(CacheState.ready.index),
            outgoing: const Value(true),
            status: Value(MsgStatus.queued.index),
          ),
          unreadInc: 0,
          isGroup: isGroup,
        );
        await _deliver(id);
      } catch (e) {
        _notice('Could not attach ${f.name}', '$e');
      }
    }
  }

  Future<(int, int)> _imageSize(String path) async {
    try {
      final buf = await ui.ImmutableBuffer.fromUint8List(
          await File(path).readAsBytes());
      final desc = await ui.ImageDescriptor.encoded(buf);
      final r = (desc.width, desc.height);
      desc.dispose();
      buf.dispose();
      return r;
    } catch (_) {
      return (0, 0);
    }
  }

  Future<void> _deliver(String id) async {
    final m = await _db.getMessage(id);
    if (m == null) return;
    final conv = await _db.getConversation(m.conversationId);
    if (conv == null) return;
    final me = state.myId;
    final isGroup = conv.isGroup;
    final List<String> targets = isGroup
        ? (await _db.memberIds(conv.id)).where((x) =>
    x != me && state.online.contains(x)).toList()
        : (state.online.contains(conv.id) ? [conv.id] : <String>[]);
    if (targets.isEmpty) {
      await _db.setStatusIfPending(
          id, isGroup ? MsgStatus.failed : MsgStatus.queued);
      return;
    }
    final ttl = isGroup ? 2 : 0;
    if (m.kind == MsgKind.text.index) {
      final frame = <String, dynamic>{
        't': 'msg',
        'id': m.id,
        'from': me,
        if (isGroup) 'gid': conv.id,
        'body': m.body,
        'ttl': ttl,
        'ts': m.createdAt,
      };
      var ok = false;
      for (final t in targets) {
        ok = await _send(t, frame) || ok;
      }
      if (ok) {
        await _db.raiseStatus([id], MsgStatus.sent);
      } else {
        await _db.setStatusIfPending(
            id, isGroup ? MsgStatus.failed : MsgStatus.queued);
      }
    } else {
      for (final t in targets) {
        await _startTransfer(
            t, m, from: me, gid: isGroup ? conv.id : null, ttl: ttl);
      }
    }
  }

  Future<void> _startTransfer(String peerId, MessageRow m,
      {required String from, String? gid, int ttl = 0, String? path}) async {
    final p = path ?? m.localPath;
    if (p == null) return;
    final tid = '${m.id}~${shortId(peerId)}';
    _transferToMsg[tid] = m.id;
    final meta = <String, dynamic>{
      'id': m.id,
      'from': from,
      if (gid != null) 'gid': gid,
      'kind': m.kind,
      'name': m.fileName,
      'size': m.fileSize,
      'mime': m.mime,
      'body': m.body,
      'w': m.width,
      'h': m.height,
      'ttl': ttl,
    };
    ref.read(transfersProvider.notifier).put(
        m.id, TransferProgress(bytes: 0, total: m.fileSize, incoming: false));
    await _db.setStatusIfPending(m.id, MsgStatus.sending);
    final ok = await _p2p.sendFile(
        peerId: peerId, transferId: tid, path: p, meta: jsonEncode(meta));
    if (!ok) {
      _transferToMsg.remove(tid);
      ref.read(transfersProvider.notifier).remove(m.id);
      await _db.setStatusIfPending(
          m.id, gid != null ? MsgStatus.failed : MsgStatus.queued);
    }
  }

  Future<void> _flushOutbox(String peerId) async {
    for (final m in await _db.queuedDirect(peerId)) {
      await _deliver(m.id);
    }
  }

  Future<void> retry(String id) async {
    await _db.setStatus(id, MsgStatus.queued);
    await _deliver(id);
  }

  Future<void> cancelTransfer(String msgId) async {
    for (final e in _transferToMsg.entries
        .where((e) => e.value == msgId)
        .toList()) {
      await _p2p.cancelTransfer(e.key);
    }
  }

  Future<void> _onFileStart(Map<String, dynamic> e) async {
    final tid = e['transferId'] as String;
    final peerId = e['peerId'] as String;
    final meta = Map<String, dynamic>.from(
        jsonDecode(e['meta'] as String) as Map);
    final id = await _ingest(peerId, meta, isFile: true);
    if (id == null) {
      _ignored.add(tid);
      return;
    }
    _transferToMsg[tid] = id;
    _inPeer[tid] = peerId;
    _inMeta[tid] = meta;
    ref.read(transfersProvider.notifier).put(id, TransferProgress(
        bytes: 0, total: (meta['size'] as num?)?.toInt() ?? 0, incoming: true));
  }

  void _onFileProgress(Map<String, dynamic> e) {
    final tid = e['transferId'] as String;
    final msg = _transferToMsg[tid];
    if (msg == null || _ignored.contains(tid)) return;
    ref.read(transfersProvider.notifier).put(
      msg,
      TransferProgress(bytes: (e['bytes'] as num).toInt(),
          total: (e['total'] as num).toInt(),
          incoming: e['incoming'] == true),
    );
  }

  Future<void> _onFileDone(Map<String, dynamic> e) async {
    final tid = e['transferId'] as String;
    final path = e['path'] as String;
    if (_ignored.remove(tid)) {
      await _storage.deleteQuietly(path);
      return;
    }
    final msgId = _transferToMsg.remove(tid);
    if (msgId == null) return;
    ref.read(transfersProvider.notifier).remove(msgId);
    await _db.setCacheState(msgId, CacheState.ready, localPath: path);
    imageCache.evict(FileImage(
        File(path)));
    final peerId = _inPeer.remove(tid);
    final meta = _inMeta.remove(tid);
    final m = await _db.getMessage(msgId);
    if (m == null || peerId == null) return;
    final read = m.status == MsgStatus.read.index && _s.readReceipts;
    await _ack(
        m.senderId, [msgId], read ? MsgStatus.read : MsgStatus.delivered);
    await _notifyIncoming(m.conversationId, m.senderId, msgId,
        _preview(enumAt(MsgKind.values, m.kind), m.body, m.fileName));
    final gid = meta?['gid'] as String?;
    final ttl = (meta?['ttl'] as num?)?.toInt() ?? 0;
    if (gid != null && ttl > 0) {
      final fresh = await _db.getMessage(msgId);
      if (fresh != null) {
        for (final t in await _db.memberIds(gid)) {
          if (t == state.myId || t == peerId || t == m.senderId) continue;
          if (state.online.contains(t)) await _startTransfer(
              t, fresh, from: m.senderId, gid: gid, ttl: ttl - 1);
        }
      }
    }
  }

  Future<void> _onFileSent(Map<String, dynamic> e) async {
    final msgId = _transferToMsg.remove(e['transferId'] as String);
    if (msgId == null) return;
    ref.read(transfersProvider.notifier).remove(msgId);
    await _db.raiseStatus([msgId], MsgStatus.sent);
  }

  Future<void> _onFileFailed(Map<String, dynamic> e) async {
    final tid = e['transferId'] as String;
    final incoming = e['incoming'] == true;
    final reason = e['reason'] as String? ?? '';
    if (_ignored.remove(tid)) return;
    final msgId = _transferToMsg.remove(tid);
    _inPeer.remove(tid);
    _inMeta.remove(tid);
    if (msgId == null) return;
    ref.read(transfersProvider.notifier).remove(msgId);
    if (incoming) {
      await _db.setCacheState(msgId,
          reason == 'cancelled' ? CacheState.cancelled : CacheState.failed);
    } else {
      final m = await _db.getMessage(msgId);
      final isGroup = (await _db.getConversation(m?.conversationId ?? ''))
          ?.isGroup ?? false;
      await _db.setStatusIfPending(msgId,
          (reason == 'link' && !isGroup) ? MsgStatus.queued : MsgStatus.failed);
    }
  }

  Future<void> deleteMessage(MessageRow m) async {
    await cancelTransfer(m.id);
    await _storage.deleteQuietly(m.localPath);
    await _db.deleteMessage(m.id);
  }

  Future<void> clearHistory(String convId) async {
    for (final m in await _db.filesOf(convId)) {
      await _storage.deleteQuietly(m.localPath);
    }
    await _db.deleteMessagesOf(convId);
  }

  Future<void> deleteChat(String convId) async {
    for (final m in await _db.filesOf(convId)) {
      await _storage.deleteQuietly(m.localPath);
    }
    await _db.deleteConversation(convId);
  }

  Future<void> setMuted(String convId, bool v) => _db.setMuted(convId, v);

  Future<void> setBlocked(String contactId, bool v) async {
    await _db.setBlocked(contactId, v);
    if (v && state.online.contains(contactId)) await disconnectPeer(contactId);
  }

  Future<void> verifyFile(String id) async {
    final m = await _db.getMessage(id);
    final p = m?.localPath;
    if (m == null || p == null) return;
    if (!await File(p).exists()) await _db.markExpired(id);
  }

  Future<void> openMessage(MessageRow m) async {
    final mime = m.mime ?? mimeForName(m.fileName ?? '');
    try {
      if (m.localPath != null && File(m.localPath!).existsSync()) {
        await _p2p.openFile(m.localPath!, mime);
      } else if (m.exportedUri != null) {
        await _p2p.openUri(m.exportedUri!, mime);
      } else {
        _notice(
            'File unavailable', 'The cached copy was removed after 30 days.');
      }
    } catch (_) {
      _notice('No app can open this file', m.fileName ?? '');
    }
  }

  Future<String> createGroup(String name, List<String> memberIds) async {
    final gid = _newId();
    final me = state.myId;
    await _db.ensureConversation(gid, isGroup: true, title: name.trim());
    await _db.setGroupMeta(gid, rev: 1);
    final infos = <MemberInfo>[
      MemberInfo(
          id: me, name: await _db.getPref('username') ?? 'Me', isAdmin: true)
    ];
    for (final id in memberIds) {
      infos.add(MemberInfo(id: id,
          name: (await _db.getContact(id))?.username ?? '',
          isAdmin: false));
    }
    await _db.replaceMembers(gid, infos);
    await _db.touchConversation(gid);
    await _broadcastGroup(gid);
    return gid;
  }

  Map<String, dynamic> _syncFrame(ConversationRow c, List<MemberRow> ms) =>
      {
        't': 'gsync',
        'gid': c.id,
        'name': c.title,
        'rev': c.rev,
        'members': [
          for (final m in ms) {
            'id': m.memberId,
            'name': m.name,
            'admin': m.isAdmin
          }
        ],
      };

  Future<void> _broadcastGroup(String gid,
      {Set<String> extra = const {}}) async {
    final c = await _db.getConversation(gid);
    if (c == null) return;
    final ms = await _db.getMembers(gid);
    final frame = _syncFrame(c, ms);
    final targets = <String>{...ms.map((m) => m.memberId), ...extra}
      ..remove(state.myId);
    for (final t in targets) {
      if (state.online.contains(t)) await _send(t, frame);
    }
  }

  Future<void> _syncGroupsTo(String peerId) async {
    for (final gid in await _db.groupIdsOf(peerId)) {
      if ((await _db.adminIds(gid)).contains(state.myId)) {
        final c = await _db.getConversation(gid);
        if (c == null) continue;
        await _send(peerId, _syncFrame(c, await _db.getMembers(gid)));
      }
    }
  }

  Future<void> _onGroupSync(String peerId, Map<String, dynamic> m) async {
    final gid = m['gid'] as String;
    final rev = (m['rev'] as num).toInt();
    final name = (m['name'] as String? ?? '').trim();
    final members = (m['members'] as List).map((x) =>
    Map<String, dynamic>.from(x as Map)).toList();
    final me = state.myId;
    final existing = await _db.getConversation(gid);
    if (existing != null) {
      if (!existing.isGroup || rev <= existing.rev) return;
      if (!(await _db.adminIds(gid)).contains(peerId)) return;
    } else if (!members.any((x) => x['id'] == peerId && x['admin'] == true)) {
      return;
    }
    if (!members.any((x) => x['id'] == me)) {
      if (existing != null) await deleteChat(gid);
      return;
    }
    await _db.ensureConversation(gid, isGroup: true, title: name);
    await _db.setGroupMeta(gid, title: name, rev: rev);
    final infos = <MemberInfo>[];
    for (final x in members) {
      final id = x['id'] as String;
      final nm = (x['name'] as String? ?? '');
      infos.add(MemberInfo(id: id, name: nm, isAdmin: x['admin'] == true));
      if (id != me) await _db.insertContactIfAbsent(
          id, nm.isEmpty ? 'FF-${shortId(id)}' : nm);
    }
    await _db.replaceMembers(gid, infos);
  }

  Future<void> _onGroupLeave(String peerId, String gid) async {
    final ms = await _db.getMembers(gid);
    if (!ms.any((x) => x.memberId == peerId)) return;
    final left = ms.where((x) => x.memberId != peerId).toList();
    if (left.isNotEmpty && !left.any((x) => x.isAdmin)) {
      final first = left.first;
      left[0] = MemberRow(groupId: first.groupId,
          memberId: first.memberId,
          name: first.name,
          isAdmin: true);
    }
    final amAdmin = left.any((x) => x.memberId == state.myId && x.isAdmin);
    await _db.replaceMembers(gid, [
      for (final x in left) MemberInfo(
          id: x.memberId, name: x.name, isAdmin: x.isAdmin)
    ]);
    if (amAdmin) {
      final c = await _db.getConversation(gid);
      await _db.setGroupMeta(gid, rev: (c?.rev ?? 0) + 1);
      await _broadcastGroup(gid);
    }
  }

  Future<void> _mutateGroup(String gid,
      {String? title, required List<MemberInfo> Function(List<
          MemberRow>) edit, Set<String> notify = const {}}) async {
    final c = await _db.getConversation(gid);
    if (c == null) return;
    final ms = await _db.getMembers(gid);
    await _db.replaceMembers(gid, edit(ms));
    await _db.setGroupMeta(gid, title: title, rev: c.rev + 1);
    await _broadcastGroup(gid, extra: notify);
  }

  Future<void> renameGroup(String gid, String name) =>
      _mutateGroup(gid, title: name.trim(), edit: _same);

  List<MemberInfo> _same(List<MemberRow> ms) =>
      [
        for (final m in ms) MemberInfo(
            id: m.memberId, name: m.name, isAdmin: m.isAdmin)
      ];

  Future<void> addGroupMembers(String gid, List<String> ids) async {
    final extra = <MemberInfo>[];
    for (final id in ids) {
      extra.add(MemberInfo(id: id,
          name: (await _db.getContact(id))?.username ?? '',
          isAdmin: false));
    }
    await _mutateGroup(gid, edit: (ms) => [..._same(ms), ...extra]);
  }

  Future<void> removeGroupMember(String gid, String id) =>
      _mutateGroup(gid, notify: {id},
          edit: (ms) => _same(ms).where((x) => x.id != id).toList());

  Future<void> setGroupAdmin(String gid, String id, bool admin) =>
      _mutateGroup(gid,
          edit: (ms) =>
          [
            for (final x in _same(ms)) x.id == id ? MemberInfo(
                id: x.id, name: x.name, isAdmin: admin) : x
          ]);

  Future<void> leaveGroup(String gid) async {
    for (final t in await _db.memberIds(gid)) {
      if (t != state.myId && state.online.contains(t)) await _send(
          t, {'t': 'gleave', 'gid': gid});
    }
    await deleteChat(gid);
  }

  Future<bool> startCall(String peerId) async {
    if (state.call.phase != CallPhase.idle) return false;
    if (!state.online.contains(peerId)) {
      _notice('Not connected', 'Connect to this person to start a call.');
      return false;
    }
    if (!(await Permission.microphone.request()).isGranted) {
      _notice('Microphone needed', 'Allow microphone access to make calls.');
      return false;
    }
    final cid = _newId();
    _callOutgoing = true;
    _up((s) =>
        s.copyWith(call: CallState(
            phase: CallPhase.outgoing, peerId: peerId, callId: cid)));
    await _send(peerId, {'t': 'call_invite', 'cid': cid});
    _callTimer?.cancel();
    _callTimer = Timer(const Duration(seconds: 40), () {
      if (state.call.phase == CallPhase.outgoing) endCall(label: 'No answer');
    });
    return true;
  }

  Future<void> _onCall(String peerId, Map<String, dynamic> m) async {
    final cid = m['cid'] as String? ?? '';
    final c = state.call;
    switch (m['t']) {
      case 'call_invite':
        final blocked = (await _db.getContact(peerId))?.blocked == true;
        if (blocked || c.phase != CallPhase.idle) {
          await _send(peerId, {
            't': 'call_reject',
            'cid': cid,
            'reason': blocked ? 'declined' : 'busy'
          });
          return;
        }
        await _db.insertContactIfAbsent(peerId, 'FF-${shortId(peerId)}');
        await _db.ensureConversation(peerId);
        _callOutgoing = false;
        _up((s) =>
            s.copyWith(call: CallState(
                phase: CallPhase.incoming, peerId: peerId, callId: cid)));
        unawaited(_startRinging(peerId));
        _callTimer?.cancel();
        _callTimer = Timer(const Duration(seconds: 40), () {
          if (state.call.phase == CallPhase.incoming) _finishCall(
              state.call, label: 'Missed call');
        });
      case 'call_accept':
        if (c.phase == CallPhase.outgoing && c.callId == cid &&
            c.peerId == peerId) await _beginAudio();
      case 'call_reject':
        if (c.callId == cid && c.peerId == peerId) {
          await _finishCall(
              c, label: m['reason'] == 'busy' ? 'Busy' : 'Call declined');
        }
      case 'call_end':
        if (c.callId == cid && c.peerId == peerId) {
          await _finishCall(c, label: c.phase == CallPhase.incoming
              ? 'Missed call'
              : 'Call ended');
        }
    }
  }

  Future<void> acceptCall() async {
    final c = state.call;
    if (c.phase != CallPhase.incoming) return;
    _stopRinging();
    if (!(await Permission.microphone.request()).isGranted) {
      _notice('Microphone needed', 'Allow microphone access to answer calls.');
      await rejectCall();
      return;
    }
    await _send(c.peerId, {'t': 'call_accept', 'cid': c.callId});
    await _beginAudio();
  }

  Future<void> _startRinging(String peerId) async {
    if (_foreground) {
      _ringing = true;
      Haptics.ring();
    } else if (_s.systemNotifications) {
      final c = await _db.getContact(peerId);
      final name = (c == null || _placeholderName.hasMatch(c.username))
          ? 'Unknown'
          : c.username;
      try {
        await _p2p.notifyCall(peerId: peerId, name: name);
      } catch (e) {
        debugPrint('call notification failed: $e');
      }
    }
  }

  void _stopRinging() {
    if (_ringing) {
      _ringing = false;
      Haptics.stopRing();
    }
    _p2p.cancelCallNotification().catchError((Object _) {});
  }

  Future<void> rejectCall() async {
    final c = state.call;
    if (c.phase != CallPhase.incoming) return;
    _stopRinging();
    await _send(
        c.peerId, {'t': 'call_reject', 'cid': c.callId, 'reason': 'declined'});
    await _finishCall(c, label: 'Call declined');
  }

  Future<void> _beginAudio() async {
    final c = state.call;
    _callTimer?.cancel();
    _stopRinging();
    try {
      await _p2p.callStart(c.peerId);
      _up((s) =>
          s.copyWith(
              call: c.copyWith(phase: CallPhase.active, startedAtMs: nowMs())));
    } catch (e) {
      await _send(c.peerId, {'t': 'call_end', 'cid': c.callId});
      await _finishCall(c, label: 'Call failed');
    }
  }

  Future<void> endCall({String label = 'Call ended'}) async {
    final c = state.call;
    if (c.phase == CallPhase.idle) return;
    await _send(c.peerId, {'t': 'call_end', 'cid': c.callId});
    await _finishCall(c, label: label);
  }

  Future<void> _finishCall(CallState c, {required String label}) async {
    _callTimer?.cancel();
    if (c.phase == CallPhase.idle) return;
    _stopRinging();
    _up((s) => s.copyWith(call: const CallState()));
    try {
      await _p2p.callStop();
    } catch (_) {}
    final active = c.phase == CallPhase.active;
    final text = active ? 'Voice call · ${formatDuration(
        Duration(milliseconds: nowMs() - c.startedAtMs))}' : label;
    final missed = !active && !_callOutgoing;
    final callId = _newId();
    await _db.recordMessage(
      MessagesCompanion.insert(
        id: callId,
        conversationId: c.peerId,
        senderId: _callOutgoing ? state.myId : c.peerId,
        createdAt: _stamp(),
        body: Value(text),
        kind: Value(MsgKind.call.index),
        outgoing: Value(_callOutgoing),
        status: Value(
            missed ? MsgStatus.delivered.index : MsgStatus.read.index),
      ),
      unreadInc: missed ? 1 : 0,
    );
    if (missed && label == 'Missed call' && !_foreground &&
        _s.systemNotifications) {
      final contact = await _db.getContact(c.peerId);
      final name = (contact == null ||
          _placeholderName.hasMatch(contact.username)) ? 'Missed call' : contact
          .username;
      try {
        await _p2p.notifyMessage(convId: c.peerId,
            title: name,
            isGroup: false,
            msgId: 'call-$callId',
            sender: name,
            text: 'Missed voice call',
            time: nowMs());
      } catch (_) {}
    }
  }

  Future<void> toggleMute() async {
    final c = state.call;
    _up((s) => s.copyWith(call: c.copyWith(muted: !c.muted)));
    await _p2p.callMuted(!c.muted);
  }

  Future<void> toggleSpeaker() async {
    final c = state.call;
    _up((s) => s.copyWith(call: c.copyWith(speaker: !c.speaker)));
    await _p2p.callSpeaker(!c.speaker);
  }
}