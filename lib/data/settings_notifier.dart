import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:firefly/data/app_settings.dart';
import 'package:firefly/data/providers.dart';

/// Settings with write-through caching.
///
/// Before, every change (including the theme) was written to the database and the UI only
/// updated when the database stream echoed the new value back, so the Appearance switch lagged by
/// a database round-trip and rebuilt twice. Now [set] updates the in-memory state synchronously
/// (the UI reacts in the same frame) and persists in the background. Echoes of our own writes are
/// ignored while writes are in flight, and skipped when identical afterwards.
class SettingsNotifier extends Notifier<AppSettings> {
  Map<String, String> _raw = const {};
  int _inflight = 0;

  @override
  AppSettings build() {
    ref.listen<AsyncValue<Map<String, String>>>(prefsProvider, (_, next) {
      final v = next.value;
      if (v == null || _inflight > 0) return;
      if (state.loaded && mapEquals(_raw, v)) return;
      _raw = Map<String, String>.of(v);
      state = AppSettings.from(_raw);
    });
    final initial = ref.read(prefsProvider).value;
    if (initial == null) return const AppSettings();
    _raw = Map<String, String>.of(initial);
    return AppSettings.from(_raw);
  }

  void set(String key, Object value) {
    final v = '$value';
    _raw = {..._raw, key: v};
    state = AppSettings.from(_raw);
    _inflight++;
    ref.read(dbProvider).setPref(key, v).whenComplete(() => _inflight--);
  }
}
