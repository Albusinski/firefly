import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/CustomUI/Avatar.dart';
import 'package:firefly/CustomUI/Dialogs.dart';
// import 'package:firefly/CustomUI/MediaFilesSection.dart';
import 'package:firefly/Screens/callscreen.dart';
import 'package:firefly/Services/Format.dart';
import 'package:firefly/data/db/database.dart';
import 'package:firefly/data/providers.dart';

enum _CAct { verify, disconnect, block, leave }

/// Informacje o rozmowie: profil kontaktu albo grupy (członkowie, admin), MEDIA / FILES.
class ChatSettingsScreen extends ConsumerStatefulWidget {
  const ChatSettingsScreen({super.key, required this.convId});

  final String convId;

  @override
  ConsumerState<ChatSettingsScreen> createState() => _ChatSettingsScreenState();
}

class _ChatSettingsScreenState extends ConsumerState<ChatSettingsScreen> {
  bool showMedia = true;

  String get id => widget.convId;

  // ───────── akcje grupy
  Future<void> _addMembers(Set<String> existing) async {
    final contacts = (ref.read(contactsProvider).value ?? const <ContactRow>[])
        .where((x) => !existing.contains(x.id) && !x.blocked)
        .toList();
    if (contacts.isEmpty) {
      showToast(context, 'Everyone you know is already in this group');
      return;
    }
    final picked = <String>{};
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text("Add members", style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final x in contacts)
                      CheckboxListTile(
                        value: picked.contains(x.id),
                        onChanged: (_) => setS(() => picked.contains(x.id) ? picked.remove(x.id) : picked.add(x.id)),
                        controlAffinity: ListTileControlAffinity.trailing,
                        secondary: FireflyAvatar(id: x.id, name: x.username, bytes: x.avatar, size: 44),
                        title: Text(x.username.isEmpty ? 'Unknown' : x.username),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: picked.isEmpty
                        ? null
                        : () {
                      Navigator.of(ctx).pop();
                      ref.read(messengerProvider.notifier).addGroupMembers(id, picked.toList());
                    },
                    child: Text(picked.isEmpty ? 'Add' : 'Add ${picked.length}'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _memberMenu(MemberRow m) {
    final msgr = ref.read(messengerProvider.notifier);
    showActionSheet(context, [
      SheetAction(
        icon: m.isAdmin ? Icons.remove_moderator_rounded : Icons.admin_panel_settings_rounded,
        label: m.isAdmin ? 'Remove admin' : 'Make admin',
        onTap: () => msgr.setGroupAdmin(id, m.memberId, !m.isAdmin),
      ),
      SheetAction(
        icon: Icons.person_remove_rounded,
        label: 'Remove from group',
        destructive: true,
        onTap: () => msgr.removeGroupMember(id, m.memberId),
      ),
    ]);
  }

  Future<void> _leaveGroup() async {
    final ok = await showConfirm(
      context,
      title: 'Leave group?',
      body: 'You will stop receiving messages from this group.',
      confirmLabel: 'Leave',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(messengerProvider.notifier).leaveGroup(id);
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  // ───────── akcje kontaktu
  Future<void> _onContactMenu(_CAct a, {required String name, required bool verified, required bool blocked}) async {
    final msgr = ref.read(messengerProvider.notifier);
    switch (a) {
      case _CAct.verify:
        if (!verified) {
          final ok = await showConfirm(
            context,
            title: 'Verify $name?',
            body: 'Ask them to open their profile on their device. If the FIREFLY ID there is exactly\n${groupedId(id)}\nmark this contact as verified.',
            confirmLabel: 'It matches',
          );
          if (!ok) return;
        }
        await ref.read(dbProvider).setVerified(id, !verified);
      case _CAct.disconnect:
        await msgr.disconnectPeer(id);
      case _CAct.block:
        if (blocked) {
          await msgr.setBlocked(id, false);
        } else if (await showConfirm(
          context,
          title: 'Block $name?',
          body: 'You will no longer receive messages or calls from this contact.',
          confirmLabel: 'Block',
          destructive: true,
        )) {
          await msgr.setBlocked(id, true);
        }
      case _CAct.leave:
        await _leaveGroup();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final conv = ref.watch(conversationProvider(id)).value;
    final isGroup = conv?.isGroup ?? false;
    final contact = ref.watch(contactProvider(id)).value;
    final members = ref.watch(membersProvider(id)).value ?? const <MemberRow>[];
    final online = ref.watch(messengerProvider.select((m) => m.online));
    final me = ref.watch(messengerProvider.select((m) => m.myId));
    final contacts = {for (final x in ref.watch(contactsProvider).value ?? const <ContactRow>[]) x.id: x};
    final msgr = ref.read(messengerProvider.notifier);

    final peerOnline = online.contains(id);
    final name = isGroup
        ? (conv?.title ?? 'Group')
        : ((contact?.username.isNotEmpty ?? false) ? contact!.username : 'FF-${shortId(id)}');
    final muted = conv?.muted ?? false;
    final verified = contact?.verified ?? false;
    final blocked = contact?.blocked ?? false;
    final amAdmin = members.any((m) => m.memberId == me && m.isAdmin);
    final onlineMembers = members.where((m) => m.memberId == me || online.contains(m.memberId)).length;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () {
                    Navigator.pop(context);
                  },
                  icon: const Icon(Icons.arrow_back),
                ),
                const Spacer(),
                if (isGroup)
                  PopupMenuButton<_CAct>(
                    onSelected: (a) => _onContactMenu(a, name: name, verified: verified, blocked: blocked),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: _CAct.leave, child: Text('Leave group')),
                    ],
                  )
                else
                  PopupMenuButton<_CAct>(
                    onSelected: (a) => _onContactMenu(a, name: name, verified: verified, blocked: blocked),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: _CAct.verify,
                        child: Text(verified ? 'Remove verification' : 'Verify contact'),
                      ),
                      if (peerOnline) const PopupMenuItem(value: _CAct.disconnect, child: Text('Disconnect')),
                      PopupMenuItem(value: _CAct.block, child: Text(blocked ? 'Unblock' : 'Block')),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Center(
              child: FireflyAvatar(
                id: id,
                name: name,
                bytes: contact?.avatar,
                group: isGroup,
                size: 110,
              ),
            ),
            const SizedBox(height: 15),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                if (verified) Icon(Icons.verified_rounded, size: 22, color: scheme.secondary),
                if (isGroup && amAdmin)
                  IconButton(
                    icon: const Icon(Icons.edit_rounded, size: 20),
                    onPressed: () async {
                      final v = await showTextPrompt(context, title: 'Group name', initial: name, maxLength: 40);
                      if (v != null) await msgr.renameGroup(id, v);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Center(
              child: isGroup
                  ? Text(
                '${members.length} members  ·  $onlineMembers online',
                style: TextStyle(color: scheme.onSurfaceVariant),
              )
                  : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: peerOnline ? Colors.green : scheme.onSurfaceVariant,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    peerOnline ? 'online' : lastSeenText(contact?.lastSeen ?? 0),
                    style: TextStyle(color: peerOnline ? Colors.green : scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (!isGroup && (contact?.bio ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(40, 14, 40, 0),
                child: Text(
                  contact!.bio,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                ),
              ),
            if (!isGroup)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: ActionChip(
                    avatar: const Icon(Icons.copy_rounded, size: 14),
                    label: Text(groupedId(id), style: const TextStyle(fontSize: 12, letterSpacing: 0.6)),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: id));
                      showToast(context, 'FIREFLY ID copied');
                    },
                  ),
                ),
              ),

            // --- AKCJE ---
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Icons.chat_bubble_rounded,
                      label: 'Message',
                      onTap: () => Navigator.pop(context),
                    ),
                  ),
                  if (!isGroup) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ActionTile(
                        icon: Icons.call_rounded,
                        label: 'Call',
                        onTap: () async {
                          final ok = await msgr.startCall(id);
                          if (ok && context.mounted) {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => const CallScreen()));
                          }
                        },
                      ),
                    ),
                  ],
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ActionTile(
                      icon: muted ? Icons.notifications_off_rounded : Icons.notifications_rounded,
                      label: muted ? 'Unmute' : 'Mute',
                      active: muted,
                      onTap: () async {
                        if (!isGroup) await msgr.openDirect(id);
                        await msgr.setMuted(id, !muted);
                      },
                    ),
                  ),
                  if (isGroup && amAdmin) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ActionTile(
                        icon: Icons.person_add_alt_1_rounded,
                        label: 'Add',
                        onTap: () => _addMembers(members.map((m) => m.memberId).toSet()),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // --- CZLONKOWIE GRUPY ---
            if (isGroup) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
                child: Text(
                  "MEMBERS",
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              for (final m in members)
                ListTile(
                  leading: FireflyAvatar(
                    id: m.memberId,
                    name: m.name,
                    bytes: contacts[m.memberId]?.avatar,
                    size: 46,
                    online: m.memberId == me || online.contains(m.memberId),
                  ),
                  title: Text(
                    m.memberId == me
                        ? 'You'
                        : ((contacts[m.memberId]?.username.isNotEmpty ?? false)
                        ? contacts[m.memberId]!.username
                        : (m.name.isEmpty ? 'Unknown' : m.name)),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (m.isAdmin)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: scheme.secondary.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'admin',
                            style: TextStyle(fontSize: 12, color: scheme.secondary, fontWeight: FontWeight.w700),
                          ),
                        ),
                      if (amAdmin && m.memberId != me)
                        IconButton(
                          icon: const Icon(Icons.more_horiz_rounded),
                          onPressed: () => _memberMenu(m),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
            ],

            // --- MEDIA / FILES ---
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(child: _buildTabButton('MEDIA', true)),
                  const SizedBox(width: 12),
                  Expanded(child: _buildTabButton('FILES', false)),
                ],
              ),
            ),

            const SizedBox(height: 20),
            // MediaTabContent(convId: id, showMedia: showMedia),
          ],
        ),
      ),
    );
  }

  Widget _buildTabButton(String title, bool isMedia) {
    final scheme = Theme.of(context).colorScheme;
    final bool isSelected = showMedia == isMedia;

    return GestureDetector(
      onTap: () {
        setState(() {
          showMedia = isMedia;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: isSelected ? scheme.primary : Colors.grey.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Center(
          child: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: isSelected ? scheme.onPrimary : Colors.grey,
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.icon, required this.label, required this.onTap, this.active = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          children: [
            Icon(icon, size: 24, color: active ? scheme.secondary : scheme.onSurface),
            const SizedBox(height: 6),
            Text(label, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
