import 'package:material_ui/material_ui.dart';

class AppSettings {
  const AppSettings({
    this.loaded = false,
    this.themeMode = ThemeMode.system,
    this.textScale = 1.0,
    this.username = '',
    this.bio = '',
    this.avatarPath,
    this.readReceipts = true,
    this.shareProfile = true,
    this.discoverable = true,
    this.autoReconnect = true,
    this.banners = true,
    this.haptics = true,
    this.systemNotifications = true,
    this.notificationPreviews = true,
  });

  final bool loaded;
  final ThemeMode themeMode;
  final double textScale;
  final String username;
  final String bio;
  final String? avatarPath;
  final bool readReceipts;
  final bool shareProfile;
  final bool discoverable;
  final bool autoReconnect;
  final bool banners;
  final bool haptics;
  final bool systemNotifications;
  final bool notificationPreviews;

  bool get onboarded => username.trim().isNotEmpty;

  static bool _b(Map<String, String> p, String k, bool d) => p[k] == null ? d : p[k] == 'true';

  factory AppSettings.from(Map<String, String> p) {
    final mode = p['themeMode'];
    return AppSettings(
      loaded: true,
      themeMode: mode == 'light' ? ThemeMode.light : (mode == 'dark' ? ThemeMode.dark : ThemeMode.system),
      textScale: double.tryParse(p['textScale'] ?? '') ?? 1.0,
      username: p['username'] ?? '',
      bio: p['bio'] ?? '',
      avatarPath: (p['avatarPath'] == null || p['avatarPath']!.isEmpty) ? null : p['avatarPath'],
      readReceipts: _b(p, 'readReceipts', true),
      shareProfile: _b(p, 'shareProfile', true),
      discoverable: _b(p, 'discoverable', true),
      autoReconnect: _b(p, 'autoReconnect', true),
      banners: _b(p, 'banners', true),
      haptics: _b(p, 'haptics', true),
      systemNotifications: _b(p, 'systemNotifications', true),
      notificationPreviews: _b(p, 'notificationPreviews', true),
    );
  }
}
