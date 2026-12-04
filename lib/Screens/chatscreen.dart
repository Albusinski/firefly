import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' hide PickedFile;
import 'package:material_ui/material_ui.dart';

import 'package:firefly/CustomUI/Avatar.dart';
import 'package:firefly/CustomUI/Dialogs.dart';
import 'package:firefly/CustomUI/MessageBubble.dart';
import 'package:firefly/Model/ChatModel.dart';
import 'package:firefly/Model/models.dart';
import 'package:firefly/Screens/callscreen.dart';
import 'package:firefly/Screens/chatsettingsscreen.dart';
import 'package:firefly/Screens/imageviewerscreen.dart';
import 'package:firefly/Screens/newchatscreen.dart';
import 'package:firefly/Services/Format.dart';
import 'package:firefly/data/db/database.dart';
import 'package:firefly/data/messenger.dart';
import 'package:firefly/data/providers.dart';

enum _Act { call, mute, search, clear, delete, block, leave }

class Chatscreen extends ConsumerStatefulWidget {
  final String convId;
  final ChatModel chatModel;
  const Chatscreen({super.key, required this.convId, required this.chatModel});

  @override
  ConsumerState<Chatscreen> createState() => _ChatscreenState();
}

class _ChatscreenState extends ConsumerState<Chatscreen> {
  final TextEditingController messageController = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final TextEditingController _query = TextEditingController();
  late final Messenger _messenger;

  bool _searching = false;
  bool _showJump = false;

  @override
  void initState() {
    super.initState();
    _messenger = ref.read(messengerProvider.notifier);
    _messenger.openChat(widget.convId);
    _scroll.addListener(() {
      final far = _scroll.hasClients && _scroll.offset > 480;
      if (far != _showJump) setState(() => _showJump = far);
    });
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _messenger.closeChat(widget.convId);
    messageController.dispose();
    _scroll.dispose();
    _query.dispose();
    super.dispose();
  }

  void sendMessage() {
    final message = messageController.text.trim();
    if (message.isEmpty) return;

    _messenger.sendText(widget.convId, message);
    messageController.clear();
  }

  // ───────── zalaczniki
  void _attach() {
    showActionSheet(context, [
      SheetAction(
        icon: Icons.photo_library_rounded,
        label: 'Photos',
        subtitle: 'Send images from your gallery',
        onTap: _pickPhotos,
      ),
      SheetAction(
        icon: Icons.videocam_rounded,
        label: 'Video',
        subtitle: 'Send a video from your gallery',
        onTap: _pickVideo,
      ),
      SheetAction(
        icon: Icons.insert_drive_file_rounded,
        label: 'File',
        subtitle: 'Any file, sent exactly as it is',
        onTap: _pickFiles,
      ),
    ]);
  }

  Future<void> _pickPhotos() async {
    final xs = await ImagePicker().pickMultiImage();
    if (xs.isEmpty) return;
    await _messenger.sendFiles(widget.convId, [
      for (final x in xs) PickedFile(path: x.path, name: x.name),
    ]);
  }

  Future<void> _pickVideo() async {
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (x == null) return;
    await _messenger.sendFiles(widget.convId, [PickedFile(path: x.path, name: x.name)]);
  }

  Future<void> _pickFiles() async {
    // file_picker 13: statyczne API, zwraca od razu liste (pusta po anulowaniu)
    final r = await FilePicker.pickFiles();
    if (r.isEmpty) return;
    await _messenger.sendFiles(widget.convId, [
      for (final f in r)
        if (f.path != null) PickedFile(path: f.path!, name: f.name, forceFile: true),
    ]);
  }

  // ───────── menu wiadomosci (dlugie przytrzymanie)
  void _messageMenu(MessageRow m) {
    final kind = enumAt(MsgKind.values, m.kind);
    final hasFile = kind != MsgKind.text &&
        kind != MsgKind.call &&
        m.localPath != null &&
        m.cacheState == CacheState.ready.index;

    showActionSheet(context, [
      if (kind == MsgKind.text)
        SheetAction(
          icon: Icons.copy_rounded,
          label: 'Copy text',
          onTap: () {
            Clipboard.setData(ClipboardData(text: m.body));
            showToast(context, 'Copied');
          },
        ),
      if (hasFile)
        SheetAction(
          icon: Icons.download_rounded,
          label: 'Save to device',
          subtitle: 'Kept in Downloads/Firefly',
          onTap: () => saveToDevice(context, ref, m),
        ),
      if (m.outgoing && m.status == MsgStatus.failed.index)
        SheetAction(
          icon: Icons.refresh_rounded,
          label: 'Try again',
          onTap: () => _messenger.retry(m.id),
        ),
      SheetAction(
        icon: Icons.delete_outline_rounded,
        label: 'Delete for me',
        destructive: true,
        onTap: () => _messenger.deleteMessage(m),
      ),
    ]);
  }

  // ───────── menu czatu (trzy kropki)
  Future<void> _onMenu(_Act a, {required bool muted}) async {
    final id = widget.convId;
    switch (a) {
      case _Act.call:
        final ok = await _messenger.startCall(id);
        if (ok && mounted) {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const CallScreen()));
        }
      case _Act.mute:
        await _messenger.setMuted(id, !muted);
        if (mounted) showToast(context, muted ? 'Notifications on' : 'Chat muted');
      case _Act.search:
        setState(() => _searching = true);
      case _Act.clear:
        if (await showConfirm(
          context,
          title: 'Clear history?',
          body: 'All messages and cached files in this chat will be removed from this device. Files you saved to Downloads stay.',
          confirmLabel: 'Clear',
          destructive: true,
        )) {
          await _messenger.clearHistory(id);
        }
      case _Act.delete:
        if (await showConfirm(
          context,
          title: 'Delete chat?',
          body: 'The conversation and its cached files will be removed from this device.',
          confirmLabel: 'Delete',
          destructive: true,
        )) {
          await _messenger.deleteChat(id);
          if (mounted) Navigator.pop(context);
        }
      case _Act.block:
        if (await showConfirm(
          context,
          title: 'Block this contact?',
          body: 'You will no longer receive messages or calls from them, and the connection will be closed.',
          confirmLabel: 'Block',
          destructive: true,
        )) {
          await _messenger.setBlocked(id, true);
        }
      case _Act.leave:
        if (await showConfirm(
          context,
          title: 'Leave group?',
          body: 'You will stop receiving messages from this group.',
          confirmLabel: 'Leave',
          destructive: true,
        )) {
          await _messenger.leaveGroup(id);
          if (mounted) Navigator.pop(context);
        }
    }
  }

  void _openInfo() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ChatSettingsScreen(convId: widget.convId)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final id = widget.convId;
    final conv = ref.watch(conversationProvider(id)).value;
    final contact = ref.watch(contactProvider(id)).value;
    final members = ref.watch(membersProvider(id)).value ?? const <MemberRow>[];
    final online = ref.watch(messengerProvider.select((m) => m.online));
    final all = ref.watch(messagesProvider(id)).value ?? const <MessageRow>[];

    final isGroup = conv?.isGroup ?? (widget.chatModel.isGroup ?? false);
    final muted = conv?.muted ?? false;
    final blocked = contact?.blocked ?? false;
    final peerOnline = online.contains(id);
    final title = isGroup
        ? ((conv?.title.isNotEmpty ?? false) ? conv!.title : (widget.chatModel.name ?? 'Group'))
        : ((contact?.username.isNotEmpty ?? false)
        ? contact!.username
        : (widget.chatModel.name ?? 'FF-${shortId(id)}'));
    final names = {for (final m in members) m.memberId: m.name};

    final onlineMembers = members.where((m) => online.contains(m.memberId)).length;
    final status = isGroup
        ? '${members.length} members${onlineMembers > 0 ? ' · $onlineMembers online' : ''}'
        : (peerOnline ? 'online' : lastSeenText(contact?.lastSeen ?? 0));

    final q = _query.text.trim().toLowerCase();
    final msgs = (_searching && q.isNotEmpty)
        ? all.where((m) => m.body.toLowerCase().contains(q) || (m.fileName ?? '').toLowerCase().contains(q)).toList()
        : all;

    final showStrip = !isGroup && !peerOnline && !blocked;

    return Scaffold(
      appBar: AppBar(
        leadingWidth: 85,
        leading: InkWell(
          onTap: () => Navigator.pop(context),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.arrow_back_ios_new, size: 20),
              const SizedBox(width: 4),
              FireflyAvatar(
                id: id,
                name: title,
                bytes: contact?.avatar,
                group: isGroup,
                size: 40,
              ),
            ],
          ),
        ),
        title: _searching
            ? TextField(
          controller: _query,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Search in chat',
            border: InputBorder.none,
            filled: false,
          ),
        )
            : InkWell(
          onTap: _openInfo,
          child: Column(
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.normal,
                  color: peerOnline && !isGroup ? Colors.green : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (_searching)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() {
                _searching = false;
                _query.clear();
              }),
            )
          else ...[
            if (!isGroup) IconButton(icon: const Icon(Icons.phone), onPressed: () => _onMenu(_Act.call, muted: muted)),
            PopupMenuButton<_Act>(
              onSelected: (a) => _onMenu(a, muted: muted),
              itemBuilder: (_) => [
                PopupMenuItem(value: _Act.mute, child: Text(muted ? 'Unmute' : 'Mute')),
                const PopupMenuItem(value: _Act.search, child: Text('Search')),
                const PopupMenuItem(value: _Act.clear, child: Text('Clear history')),
                if (isGroup)
                  const PopupMenuItem(value: _Act.leave, child: Text('Leave group'))
                else ...const [
                  PopupMenuItem(value: _Act.delete, child: Text('Delete chat')),
                  PopupMenuItem(value: _Act.block, child: Text('Block')),
                ],
              ],
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // ---- LISTA WIADOMOŚCI ----
            Expanded(
              child: Stack(
                children: [
                  msgs.isEmpty
                      ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 36),
                      child: Text(
                        _searching ? "No messages found" : "Brak wiadomości\nEncrypted, device to device.",
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                      ),
                    ),
                  )
                      : ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    itemCount: msgs.length,
                    itemBuilder: (context, i) => _item(msgs, i, isGroup, names),
                  ),
                  if (_showJump)
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: FloatingActionButton.small(
                        heroTag: null,
                        onPressed: () => _scroll.animateTo(
                          0,
                          duration: const Duration(milliseconds: 380),
                          curve: Curves.easeOutCubic,
                        ),
                        child: const Icon(Icons.keyboard_arrow_down_rounded),
                      ),
                    ),
                ],
              ),
            ),

            // ---- PASEK "NIE POŁĄCZONO" ----
            if (showStrip) _strip(scheme, title),

            // ---- POLE WPISYWANIA ----
            if (blocked)
              _blockedBar(scheme, title)
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 10),
                    child: IconButton(
                      onPressed: _attach,
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: TextFormField(
                        controller: messageController,
                        minLines: 1,
                        maxLines: 10,
                        maxLength: 256,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          hintText: "Wpisz wiadomość...",
                          counterText: '', // ukrywa licznik 0/256
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: IconButton(
                      onPressed: sendMessage,
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _strip(ColorScheme scheme, String title) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(Icons.link_off_rounded, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Not connected. Messages send when $title is in range.',
              maxLines: 2,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: () async {
              final ok = await _messenger.reconnectPeer(widget.convId);
              if (!ok && mounted) {
                showToast(context, 'Find $title in New Chat to reconnect');
                Navigator.push(context, MaterialPageRoute(builder: (_) => const NewChatScreen()));
              }
            },
            child: const Text('Reconnect'),
          ),
        ],
      ),
    );
  }

  Widget _blockedBar(ColorScheme scheme, String title) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Icon(Icons.block_rounded, size: 18, color: scheme.error),
          const SizedBox(width: 10),
          Expanded(child: Text('You blocked $title', style: TextStyle(color: scheme.onSurfaceVariant))),
          TextButton(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: () => _messenger.setBlocked(widget.convId, false),
            child: const Text('Unblock'),
          ),
        ],
      ),
    );
  }

  Widget _item(List<MessageRow> msgs, int i, bool isGroup, Map<String, String> names) {
    final m = msgs[i];
    final older = i + 1 < msgs.length ? msgs[i + 1] : null;

    bool apart(MessageRow a, MessageRow? b) =>
        b == null ||
            b.senderId != a.senderId ||
            b.kind == MsgKind.call.index ||
            a.kind == MsgKind.call.index ||
            (a.createdAt - b.createdAt).abs() > 180000 ||
            !sameDay(
              DateTime.fromMillisecondsSinceEpoch(a.createdAt),
              DateTime.fromMillisecondsSinceEpoch(b.createdAt),
            );

    final first = apart(m, older);
    final showDate = older == null ||
        !sameDay(
          DateTime.fromMillisecondsSinceEpoch(m.createdAt),
          DateTime.fromMillisecondsSinceEpoch(older.createdAt),
        );

    return Column(
      key: ValueKey(m.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showDate) _DateChip(ms: m.createdAt),
        MessageBubble(
          m: m,
          first: first,
          isGroup: isGroup,
          senderName: names[m.senderId] ?? 'FF-${shortId(m.senderId)}',
          onLongPress: () => _messageMenu(m),
        ),
      ],
    );
  }
}

class _DateChip extends StatelessWidget {
  const _DateChip({required this.ms});

  final int ms;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            formatDay(ms),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}
