import 'package:flutter/services.dart';

class P2pClient {
  static const MethodChannel _m = MethodChannel('firefly/p2p');
  static const EventChannel _e = EventChannel('firefly/p2p/events');

  Stream<Map<String, dynamic>> events() => _e.receiveBroadcastStream().map(
    (e) => Map<String, dynamic>.from(e as Map),
  );

  Future<Map<String, dynamic>> init() async => Map<String, dynamic>.from(
    await _m.invokeMethod<Map<Object?, Object?>>('init') ?? const {},
  );

  Future<void> setAdvertisement({
    required String id,
    required String name,
    required bool enabled,
  }) => _m.invokeMethod('setAdvertisement', {
    'id': id,
    'name': name,
    'enabled': enabled,
  });

  Future<void> startDiscovery({bool restart = false}) =>
      _m.invokeMethod('startDiscovery', {'restart': restart});
  Future<void> stopDiscovery() => _m.invokeMethod('stopDiscovery');
  Future<void> connect(String address) =>
      _m.invokeMethod('connect', {'address': address});
  Future<void> reconnect(String address) =>
      _m.invokeMethod('reconnect', {'address': address});
  Future<void> cancelConnect() => _m.invokeMethod('cancelConnect');
  Future<void> disconnectPeer(String peerId) =>
      _m.invokeMethod('disconnectPeer', {'peerId': peerId});
  Future<void> disconnectAll() => _m.invokeMethod('disconnectAll');

  Future<bool> sendFrame(String peerId, String json) async {
    try {
      return await _m.invokeMethod<bool>('sendFrame', {
            'peerId': peerId,
            'data': json,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> sendFile({
    required String peerId,
    required String transferId,
    required String path,
    required String meta,
  }) async {
    try {
      return await _m.invokeMethod<bool>('sendFile', {
            'peerId': peerId,
            'transferId': transferId,
            'path': path,
            'meta': meta,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> cancelTransfer(String transferId) =>
      _m.invokeMethod('cancelTransfer', {'transferId': transferId});

  Future<String> exportFile({
    required String path,
    required String name,
    required String mime,
  }) async =>
      (await _m.invokeMethod<String>('exportFile', {
        'path': path,
        'name': name,
        'mime': mime,
      })) ??
      '';

  Future<void> openFile(String path, String mime) =>
      _m.invokeMethod('openFile', {'path': path, 'mime': mime});
  Future<void> openUri(String uri, String mime) =>
      _m.invokeMethod('openUri', {'uri': uri, 'mime': mime});
  Future<void> openWifiSettings() => _m.invokeMethod('openWifiSettings');
  Future<void> openLocationSettings() =>
      _m.invokeMethod('openLocationSettings');
  Future<void> openNotificationSettings() =>
      _m.invokeMethod('openNotificationSettings');

  Future<bool> notificationsEnabled() async =>
      (await _m.invokeMethod<bool>('notificationsEnabled')) ?? false;

  Future<void> notifyMessage({
    required String convId,
    required String title,
    required bool isGroup,
    required String msgId,
    required String sender,
    required String text,
    required int time,
  }) => _m.invokeMethod('notifyMessage', {
    'convId': convId,
    'title': title,
    'isGroup': isGroup,
    'msgId': msgId,
    'sender': sender,
    'text': text,
    'time': time,
  });

  Future<void> notifyCall({required String peerId, required String name}) =>
      _m.invokeMethod('notifyCall', {'peerId': peerId, 'name': name});
  Future<void> cancelNotification(String convId) =>
      _m.invokeMethod('cancelNotification', {'convId': convId});
  Future<void> cancelCallNotification() =>
      _m.invokeMethod('cancelCallNotification');

  Future<void> callStart(String peerId) =>
      _m.invokeMethod('callStart', {'peerId': peerId});
  Future<void> callStop() => _m.invokeMethod('callStop');
  Future<void> callMuted(bool v) => _m.invokeMethod('callMuted', {'muted': v});
  Future<void> callSpeaker(bool v) => _m.invokeMethod('callSpeaker', {'on': v});
}
