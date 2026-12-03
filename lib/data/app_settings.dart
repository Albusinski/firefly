import 'package:material_ui/material_ui.dart';

class AppSettings {
  const AppSettings({
    this.loaded = false,
    this.themeMode = ThemeMode.system,
    this.textScale = 1.0,
    this.username = '',
    this.bio = '',
    this.avatarPath,
  });

  final bool loaded;
  final ThemeMode themeMode;
  final double textScale;
  final String username;
  final String bio;
  final String? avatarPath;

  bool get onboarded => username.trim().isNotEmpty;

  static ThemeMode parseMode(String? mode) =>
      mode == 'light' ? ThemeMode.light : (mode == 'dark' ? ThemeMode.dark : ThemeMode.system);

  static String modeName(ThemeMode m) => m == ThemeMode.light ? 'light' : (m == ThemeMode.dark ? 'dark' : 'system');

  factory AppSettings.from(Map<String, String> p) {
    return AppSettings(
      loaded: true,
      themeMode: parseMode(p['themeMode']),
      textScale: double.tryParse(p['textScale'] ?? '') ?? 1.0,
      username: p['username'] ?? '',
      bio: p['bio'] ?? '',
      avatarPath: (p['avatarPath'] == null || p['avatarPath']!.isEmpty) ? null : p['avatarPath'],
    );
  }
}
