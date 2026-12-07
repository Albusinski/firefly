import 'package:flutter/services.dart';

class Haptics {
  Haptics._();

  static const _channel = MethodChannel('firefly/p2p');

  static bool enabled = true;

  static void tick() => _fire('tick');

  static void click() => _fire('click');

  static void heavy() => _fire('heavy');

  static void message() => _fire('message');

  static void ring() => _fire('ring');

  static void stopRing() {
    _channel.invokeMethod<void>('hapticStop').catchError((Object _) {});
  }

  static Future<({bool hasMotor, bool systemTouchFeedback})> status() async {
    try {
      final m = await _channel.invokeMethod<Map<Object?, Object?>>(
        'hapticSupported',
      );
      return (
        hasMotor: m?['hasMotor'] == true,
        systemTouchFeedback: m?['systemTouchFeedback'] != false,
      );
    } catch (_) {
      return (hasMotor: false, systemTouchFeedback: true);
    }
  }

  static Future<bool> test() => _invoke('click', force: true);

  static Future<void> _fire(String kind) async {
    if (!enabled) return;
    await _invoke(kind);
  }

  static Future<bool> _invoke(String kind, {bool force = false}) async {
    try {
      final ok =
          await _channel.invokeMethod<bool>('haptic', {
            'kind': kind,
            'force': force,
          }) ??
          false;
      if (!ok) _fallback(kind);
      return ok;
    } on MissingPluginException {
      _fallback(kind);
    } on PlatformException {
      _fallback(kind);
    }
    return false;
  }

  static void _fallback(String kind) {
    switch (kind) {
      case 'tick':
        HapticFeedback.selectionClick();
      case 'click':
        HapticFeedback.lightImpact();
      case 'heavy':
        HapticFeedback.heavyImpact();
      default:
        HapticFeedback.mediumImpact();
    }
  }
}
