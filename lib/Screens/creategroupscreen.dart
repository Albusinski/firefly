import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/CustomUI/Avatar.dart';
import 'package:firefly/Model/ChatModel.dart';
import 'package:firefly/Screens/chatscreen.dart';
import 'package:firefly/data/providers.dart';

/// Nowa grupa: nazwa + wybór osób z zapisanych kontaktów.
class CreateGroupScreen extends ConsumerStatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  ConsumerState<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends ConsumerState<CreateGroupScreen> {
  final _name = TextEditingController();
  final _picked = <String>{};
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

  Future<void> _create() async {
    setState(() => _busy = true);
    final title = _name.text.trim();
    final gid = await ref.read(messengerProvider.notifier).createGroup(title, _picked.toList());
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => Chatscreen(
          convId: gid,
          chatModel: ChatModel(id: gid, name: title, isGroup: true),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final contacts = ref.watch(contactsProvider).value ?? const [];
    final online = ref.watch(messengerProvider.select((m) => m.online));
    final me = ref.watch(messengerProvider.select((m) => m.myId));
    final list = contacts.where((x) => x.id != me && !x.blocked).toList();
    final ready = _name.text.trim().isNotEmpty && _picked.isNotEmpty && !_busy;

    return Scaffold(
      appBar: AppBar(
        title: const Text("New group"),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: ready ? _create : null,
        icon: const Icon(Icons.check_rounded),
        label: Text(_busy ? "Creating…" : "Create group"),
      ),
      body: SafeArea(
        child: list.isEmpty
            ? Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.group_add_rounded, size: 48, color: scheme.onSurfaceVariant),
                const SizedBox(height: 12),
                const Text("No contacts yet", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(
                  "Connect to people first. Anyone you have chatted with can be added to a group.",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                ),
              ],
            ),
          ),
        )
            : ListView(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 100),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _name,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: "Group name", counterText: ''),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 6),
              child: Text(
                "MEMBERS  ·  ${_picked.length} selected",
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            for (final x in list)
              CheckboxListTile(
                value: _picked.contains(x.id),
                onChanged: (_) => setState(() => _picked.contains(x.id) ? _picked.remove(x.id) : _picked.add(x.id)),
                controlAffinity: ListTileControlAffinity.trailing,
                secondary: FireflyAvatar(
                  id: x.id,
                  name: x.username,
                  bytes: x.avatar,
                  size: 48,
                  online: online.contains(x.id),
                ),
                title: Text(x.username.isEmpty ? 'Unknown' : x.username),
              ),
          ],
        ),
      ),
    );
  }
}
