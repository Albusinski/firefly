import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:firefly/Services/Format.dart';
import 'package:firefly/Services/SettingsService.dart';
import 'package:firefly/data/db/database.dart';
import 'package:firefly/data/providers.dart';

class SettingsNetwork extends ConsumerStatefulWidget {
  const SettingsNetwork({super.key});

  @override
  ConsumerState<SettingsNetwork> createState() => _SettingsNetworkState();
}

class _SettingsNetworkState extends ConsumerState<SettingsNetwork> {
  // --- Uprawnienie dla Wi-Fi Direct ---
  Future<void> _requestPermission() async {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdk = androidInfo.version.sdkInt;

    final permission = sdk >= 33
        ? Permission.nearbyWifiDevices
        : Permission.locationWhenInUse;

    var status = await permission.status;
    if (!status.isGranted) {
      status = await permission.request();
    }

    if (!mounted) return;

    if (status.isGranted) {
      _toast("Permission granted");
    } else if (status.isPermanentlyDenied) {
      _toast("Permission denied. Enable it in app settings.");
      await openAppSettings();
    } else {
      _toast("Permission denied");
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const green = Colors.green;
    final ms = ref.watch(messengerProvider);
    final msgr = ref.read(messengerProvider.notifier);
    final savedName = ref.watch(deviceNameProvider);
    final deviceName = ms.deviceName.isNotEmpty ? ms.deviceName : savedName;
    final wifiEnabled = ms.wifiEnabled;
    final contacts = ref.watch(contactsProvider).value ?? const <ContactRow>[];
    final links = contacts.where((x) => ms.online.contains(x.id)).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text("Network"),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            // --- WI-FI ---
            ListTile(
              leading: const Icon(Icons.wifi_rounded),
              title: const Text("Wi-Fi"),
              subtitle: Text(
                wifiEnabled
                    ? "Wi-Fi Direct is available"
                    : "Turn Wi-Fi on to connect to people nearby",
              ),
              trailing: Text(
                wifiEnabled ? "On" : "Off",
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: wifiEnabled ? green : scheme.error,
                ),
              ),
              onTap: msgr.openWifiSettings,
            ),

            // --- TO URZĄDZENIE ---
            ListTile(
              leading: const Icon(Icons.smartphone_rounded),
              title: const Text("This device"),
              subtitle: Text(deviceName.isEmpty ? "Unknown" : deviceName),
            ),

            // --- UPRAWNIENIE ---
            ListTile(
              leading: const Icon(Icons.shield_rounded),
              title: const Text("Nearby devices permission"),
              subtitle: const Text("Required for discovery"),
              onTap: _requestPermission,
            ),

            // --- AUTO-RECONNECT ---
            SwitchListTile(
              secondary: const Icon(Icons.sync_rounded),
              title: const Text("Auto-reconnect"),
              subtitle: const Text("Retry when a connection drops"),
              value: settings.autoReconnect,
              onChanged: (v) async {
                await settings.set('autoReconnect', v);
                if (mounted) setState(() {});
              },
            ),

            // --- POŁĄCZONE TERAZ ---
            const _SectionHeader("CONNECTED NOW"),
            if (links.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  "No active connections",
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              )
            else
              for (final x in links)
                ListTile(
                  leading: const Icon(Icons.link_rounded),
                  title: Text(x.username.isEmpty ? 'FF-${shortId(x.id)}' : x.username),
                  subtitle: const Text("Encrypted link"),
                  trailing: OutlinedButton(
                    onPressed: () => msgr.disconnectPeer(x.id),
                    child: const Text("Disconnect"),
                  ),
                ),

            // --- DISCONNECT ALL (tylko gdy jest więcej niż 1) ---
            if (links.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Center(
                  child: OutlinedButton.icon(
                    onPressed: msgr.disconnectAll,
                    icon: const Icon(Icons.link_off_rounded),
                    label: const Text("Disconnect all"),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: scheme.error,
                      side: BorderSide(color: scheme.error),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}