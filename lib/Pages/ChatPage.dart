import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/CustomUI/CustomCard.dart';
import 'package:firefly/CustomUI/Dialogs.dart';
import 'package:firefly/Model/ChatModel.dart';
import 'package:firefly/Screens/chatscreen.dart';
import 'package:firefly/Screens/newchatscreen.dart';
import 'package:firefly/Services/Format.dart';
import 'package:firefly/data/providers.dart';
import 'package:firefly/Model/models.dart';

ChatModel _toModel(ChatListItem c, bool online) {
  var text = c.preview;
  final k = c.lastKind;
  if (c.isGroup && k != null && k != MsgKind.call && !c.lastOutgoing && c.lastSender != null) {
    text = '${c.lastSender}: $text';
  }
  return ChatModel(
    id: c.id,
    name: c.title,
    isGroup: c.isGroup,
    currentMessage: text,
    time: formatListTime(c.lastActivity),
    avatar: c.avatar,
    unread: c.unread,
    muted: c.muted,
    online: online,
    lastOutgoing: c.lastOutgoing,
    lastKind: c.lastKind,
    lastStatus: c.lastStatus,
  );
}

class ChatPage extends ConsumerWidget {
  const ChatPage({super.key, this.query = ''});

  /// Tekst z wyszukiwarki w AppBarze (puste = wszystkie czaty)
  final String query;

  void _openChat(BuildContext context, ChatListItem c, bool online) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Chatscreen(convId: c.id, chatModel: _toModel(c, online)),
      ),
    );
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, ChatListItem c) {
    final m = ref.read(messengerProvider.notifier);
    return showActionSheet(context, [
      SheetAction(
        icon: c.muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
        label: c.muted ? 'Unmute' : 'Mute',
        onTap: () => m.setMuted(c.id, !c.muted),
      ),
      SheetAction(
        icon: Icons.delete_outline_rounded,
        label: c.isGroup ? 'Leave group' : 'Delete chat',
        destructive: true,
        onTap: () async {
          final ok = await showConfirm(
            context,
            title: c.isGroup ? 'Leave group?' : 'Delete chat?',
            body: c.isGroup
                ? 'You will stop receiving messages from this group.'
                : 'Messages and cached files in this chat will be removed from this device.',
            confirmLabel: c.isGroup ? 'Leave' : 'Delete',
            destructive: true,
          );
          if (!ok) return;
          c.isGroup ? await m.leaveGroup(c.id) : await m.deleteChat(c.id);
        },
      ),
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chats = ref.watch(chatsProvider);
    final online = ref.watch(messengerProvider.select((m) => m.online));

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const NewChatScreen()),
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text("New Chat"),
      ),
      body: chats.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (all) {
          if (all.isEmpty) return const Center(child: Text('Brak czatów'));
          final q = query.trim().toLowerCase();
          final list = q.isEmpty
              ? all
              : all.where((x) => x.title.toLowerCase().contains(q) || x.preview.toLowerCase().contains(q)).toList();
          if (list.isEmpty) return const Center(child: Text('Nothing found'));
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 90),
            itemCount: list.length,
            itemBuilder: (context, i) {
              final c = list[i];
              final isOn = online.contains(c.id);
              return InkWell(
                onTap: () => _openChat(context, c, isOn),
                onLongPress: () => _menu(context, ref, c),
                child: CustomCard(chatModel: _toModel(c, isOn)),
              );
            },
          );
        },
      ),
    );
  }
}
