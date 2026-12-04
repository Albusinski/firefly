import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/Services/Permissions.dart';
import 'package:firefly/data/providers.dart';

/// Pierwsze uruchomienie: wybór nazwy użytkownika (bez niej nikt Cię nie zobaczy w pobliżu).
class Welcomescreen extends ConsumerStatefulWidget {
  const Welcomescreen({super.key});

  @override
  ConsumerState<Welcomescreen> createState() => _WelcomescreenState();
}

class _WelcomescreenState extends ConsumerState<Welcomescreen> {
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() => _busy = true);
    await ref.read(dbProvider).setPref('username', _name.text.trim());
    await requestP2pPermissions();
    await ref.read(messengerProvider.notifier).refreshAdvertisement();
    // Root przełączy się na ekran główny, gdy tylko username trafi do bazy.
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canGo = _name.text.trim().isNotEmpty && !_busy;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 40, 28, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(),
              Icon(Icons.wifi_tethering_rounded, size: 72, color: scheme.secondary),
              const SizedBox(height: 12),
              Text(
                'Firefly',
                style: TextStyle(fontSize: 46, fontWeight: FontWeight.w700, color: scheme.primary),
              ),
              const SizedBox(height: 12),
              Text(
                'Chat directly with people nearby.\nNo servers. No accounts. No signal needed.',
                style: TextStyle(fontSize: 17, height: 1.5, color: scheme.onSurfaceVariant),
              ),
              const Spacer(),
              TextField(
                controller: _name,
                maxLength: 32,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Choose a username', counterText: ''),
                onSubmitted: (_) => canGo ? _go() : null,
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: canGo ? _go : null,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: const Text('Continue'),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Next, Android will ask for permission to find nearby devices. That is how Wi-Fi Direct works.',
                style: TextStyle(fontSize: 12.5, height: 1.45, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
