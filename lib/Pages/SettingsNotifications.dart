import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:firefly/Model/models.dart';
import 'package:firefly/Services/SettingsService.dart';
import 'package:firefly/data/providers.dart';

class Settingsnotifications extends ConsumerStatefulWidget {
  const Settingsnotifications({super.key});

  @override
  ConsumerState<Settingsnotifications> createState() => _SettingsnotificationsState();
}

class _SettingsnotificationsState extends ConsumerState<Settingsnotifications> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final msgr = ref.read(messengerProvider.notifier);
    final muted = (ref.watch(chatsProvider).value ?? const <ChatListItem>[])
        .where((x) => x.muted)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text("Notifications"),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            // --- PRZEŁĄCZNIKI ---
            SwitchListTile(
              secondary: const Icon(Icons.vertical_align_top_rounded),
              title: const Text("In-app banners"),
              subtitle: const Text("Show a banner for messages in other chats"),
              value: settings.banners,
              onChanged: (v) {
                setState(() {
                  settings.set('banners', v);
                });
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.vibration_rounded),
              title: const Text("Haptics"),
              subtitle: const Text("Vibrate for incoming messages and calls"),
              value: settings.haptics,
              onChanged: (v) {
                setState(() {
                  settings.set('haptics', v);
                });
              },
            ),

            // --- WYCISZONE CZATY ---
            const _SectionHeader("MUTED CHATS"),
            if (muted.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  "No muted chats",
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              )
            else
              for (final x in muted)
                ListTile(
                  leading: const Icon(Icons.notifications_off_rounded),
                  title: Text(x.title),
                  trailing: OutlinedButton(
                    onPressed: () => msgr.setMuted(x.id, false),
                    child: const Text("Unmute"),
                  ),
                ),

            // --- NOTKA ---
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: Text(
                "Firefly talks directly to nearby devices, so messages arrive while the app is open and connected.",
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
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
