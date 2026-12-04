import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/CustomUI/Avatar.dart';
import 'package:firefly/Model/ChatModel.dart';
import 'package:firefly/Model/models.dart';
import 'package:firefly/Screens/chatscreen.dart';
import 'package:firefly/Screens/creategroupscreen.dart';
import 'package:firefly/Services/Format.dart';
import 'package:firefly/Services/Permissions.dart';
import 'package:firefly/data/db/database.dart';
import 'package:firefly/data/messenger.dart';
import 'package:firefly/data/providers.dart';

class _Person {
  final String id;
  final String name;
  final String subtitle;
  final Uint8List? avatar;
  final NearbyPeer? peer;
  const _Person(this.id, this.name, this.subtitle, {this.avatar, this.peer});
}

class NewChatScreen extends ConsumerStatefulWidget {
  const NewChatScreen({super.key});

  @override
  ConsumerState<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends ConsumerState<NewChatScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _radar;
  late final Messenger _messenger;
  bool _permitted = true;

  @override
  void initState() {
    super.initState();
    _radar = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();

    _messenger = ref.read(messengerProvider.notifier);
    Future<void>(() async {
      final ok = await requestP2pPermissions();
      if (mounted) setState(() => _permitted = ok);
      if (ok) await _messenger.startDiscovery();
    });
  }

  @override
  void dispose() {
    // to tu musi byc bp nie bedzie dzialac
    _radar.dispose();
    _messenger.stopDiscovery();
    super.dispose();
  }

  Future<void> _openChat(_Person p) async {
    await _messenger.openDirect(p.id);
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => Chatscreen(
          convId: p.id,
          chatModel: ChatModel(
            id: p.id,
            name: p.name,
            isGroup: false,
            currentMessage: "",
            time: "",
          ),
        ),
      ),
    );
  }

  Future<void> _restartDiscovery() async {
    // await _messenger.stopDiscovery();
    // nie wiem cos tego typu
    // await _messenger.startDiscovery();
  }

  // Future<void> _fixProblem() async {
  //   if (!_permitted) {
  //     final ok = await requestP2pPermissions();
  //     if (!mounted) return;
  //     setState(() => _permitted = ok);
  //     if (ok) await _messenger.startDiscovery();
  //   } else {
  //     await _messenger.openWifiSettings();
  //   }
  // }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.paddingOf(context).bottom;

    final ms = ref.watch(messengerProvider);
    final contacts = ref.watch(contactsProvider).value ?? const <ContactRow>[];

    ref.listen<String?>(messengerProvider.select((m) => m.justConnected), (_, next) {
      if (next != null) {
        _messenger.consumeJustConnected();
        final c = contacts.where((x) => x.id == next);
        final name = c.isNotEmpty && c.first.username.isNotEmpty ? c.first.username : 'FF-${shortId(next)}';
        _openChat(_Person(next, name, ''));
      }
    });

    String nameOf(ContactRow x) => x.username.isEmpty ? 'FF-${shortId(x.id)}' : x.username;

    final connected = [
      for (final x in contacts)
        if (ms.online.contains(x.id))
          _Person(x.id, nameOf(x), "Connected · tap to chat", avatar: x.avatar),
    ];
    final nearby = [
      for (final p in ms.nearby)
        if (p.fireflyId == null || !ms.online.contains(p.fireflyId))
          _Person(
            p.fireflyId ?? p.address,
            p.displayName,
            p.isFirefly ? "Firefly · ${shortId(p.fireflyId!)}" : "Wi-Fi Direct device",
            peer: p,
          ),
    ];
    final saved = [
      for (final x in contacts)
        if (!ms.online.contains(x.id) && x.id != ms.myId && !x.blocked)
          _Person(x.id, nameOf(x), lastSeenText(x.lastSeen), avatar: x.avatar),
    ];

    final busy = ms.phase != LinkPhase.idle;
    final failed = ms.phase == LinkPhase.failed;

    final headline = !_permitted
        ? "Permission needed"
        : !ms.wifiEnabled
        ? "Wi-Fi is off"
        : ms.discovering
        ? "Looking for people nearby…"
        : "Discovery paused";

    return Scaffold(
      appBar: AppBar(
        title: const Text("New chat"),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _restartDiscovery,
          ),
        ],
      ),
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.only(
              bottom: bottom + (busy ? 150 : 40),
            ),
            children: [
              const SizedBox(height: 16),
              //  ms.discovering && ms.wifiEnabled && _permitted w przyszlosci moze nie wiem zaleznie od stanu
              Center(child: _buildRadar(scheme)),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  headline,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(40, 8, 40, 20),
                child: Text(
                  "Ask them to open this screen too. Devices appear here as soon as they are in range.",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                ),
              ),
              if (!_permitted || !ms.wifiEnabled)
                Padding(
                  padding: const EdgeInsets.only(bottom: 80),
                  child: Center(
                    child: FilledButton.icon(
                      onPressed: () {},
                      // _fixProblem
                      icon: Icon(!_permitted ? Icons.shield_rounded : Icons.wifi_rounded),
                      label: Text(!_permitted ? "Grant permission" : "Wi-Fi settings"),
                    ),
                  ),
                ),

              ListTile(
                leading: CircleAvatar(
                  radius: 26,
                  backgroundColor: scheme.primary,
                  child: Icon(Icons.group_add_rounded, color: scheme.onPrimary),
                ),
                title: const Text("New group"),
                subtitle: const Text("Chat with several people at once"),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
                ),
              ),

              if (connected.isNotEmpty) ...[
                const _SectionHeader("CONNECTED"),
                for (final p in connected)
                  _PersonTile(
                    person: p,
                    online: true,
                    trailing: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
                    onTap: () => _openChat(p),
                  ),
              ],

              if (nearby.isNotEmpty) ...[
                const _SectionHeader("NEARBY"),
                for (final p in nearby) _nearbyTile(p, busy),
              ],

              if (saved.isNotEmpty) ...[
                const _SectionHeader("SAVED CONTACTS"),
                for (final p in saved)
                  _PersonTile(
                    person: p,
                    online: false,
                    trailing: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
                    onTap: () => _openChat(p),
                  ),
              ],
            ],
          ),

          if (busy)
            Positioned(
              left: 14,
              right: 14,
              bottom: 14 + bottom,
              child: Card(
                elevation: 6,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      if (failed)
                        Icon(Icons.error_outline_rounded, color: scheme.error, size: 28)
                      else
                        const SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(strokeWidth: 2.6),
                        ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              failed
                                  ? "Connection failed"
                                  : "Connecting${ms.connectingTo != null ? ' to ${ms.connectingTo}' : ''}",
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              ms.phaseMessage ?? "They will see an invitation to accept.",
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: failed ? _messenger.dismissPhase : _messenger.cancelConnect,
                        child: Text(failed ? "Dismiss" : "Cancel"),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _nearbyTile(_Person p, bool busy) {
    final peer = p.peer!;
    final scheme = Theme.of(context).colorScheme;
    final unavailable = peer.status == 4;
    final invited = peer.status == 1;

    Widget trailing;
    if (unavailable) {
      trailing = Text("Busy", style: TextStyle(color: scheme.onSurfaceVariant));
    } else if (invited) {
      trailing = Text(
        "Invited",
        style: TextStyle(color: scheme.secondary, fontWeight: FontWeight.w700),
      );
    } else {
      trailing = FilledButton(
        onPressed: busy ? null : () => _messenger.connectTo(peer),
        child: const Text("Connect"),
      );
    }

    return Opacity(
      opacity: unavailable ? 0.45 : 1,
      child: _PersonTile(person: p, online: false, trailing: trailing),
    );
  }

  Widget _buildRadar(ColorScheme scheme) {
    const size = 220.0;
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: _radar,
        builder: (context, _) {
          return Stack(
            alignment: Alignment.center,
            children: [
              for (int i = 0; i < 3; i++) _wave((_radar.value + i / 3) % 1.0, size, scheme),
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.outlineVariant),
                  boxShadow: [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.25),
                      blurRadius: 30,
                    ),
                  ],
                ),
                child: Icon(Icons.wifi_tethering_rounded, size: 36, color: scheme.primary),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _wave(double t, double maxSize, ColorScheme scheme) {
    final d = 120 + (maxSize - 87) * t;
    return Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: scheme.primary.withValues(alpha: (1 - t) * 0.5),
          width: 120,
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

class _PersonTile extends StatelessWidget {
  const _PersonTile({
    required this.person,
    required this.online,
    required this.trailing,
    this.onTap,
  });

  final _Person person;
  final bool online;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: FireflyAvatar(
        id: person.id,
        name: person.name,
        bytes: person.avatar,
        online: online,
        size: 52,
      ),
      title: Text(person.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        person.subtitle,
        style: TextStyle(color: online ? Colors.green : scheme.onSurfaceVariant),
      ),
      trailing: trailing,
    );
  }
}
