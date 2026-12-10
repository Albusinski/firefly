import 'package:material_ui/material_ui.dart';
import 'package:firefly/CustomUI/Avatar.dart';
import 'package:firefly/Model/ChatModel.dart';
import 'package:firefly/Model/models.dart';

class CustomCard extends StatelessWidget {
  const CustomCard({
    super.key,
    required this.chatModel,
  });

  final ChatModel chatModel;

  IconData? _kindIcon() {
    switch (chatModel.lastKind) {
      case MsgKind.image:
        return Icons.image_rounded;
      case MsgKind.video:
        return Icons.videocam_rounded;
      case MsgKind.file:
        return Icons.insert_drive_file_rounded;
      case MsgKind.call:
        return Icons.call_rounded;
      default:
        return null;
    }
  }

  /// Znaczek statusu ostatniej wiadomosci - tylko dla wiadomosci wyslanych przez nas.
  Widget? _tick(ColorScheme scheme) {
    final k = chatModel.lastKind;
    if (!chatModel.lastOutgoing || chatModel.lastStatus == null || k == null || k == MsgKind.call) {
      return null;
    }
    switch (chatModel.lastStatus!) {
      case MsgStatus.queued:
      case MsgStatus.sending:
        return Icon(Icons.schedule_rounded, size: 16, color: scheme.onSurfaceVariant);
      case MsgStatus.sent:
        return Icon(Icons.check_rounded, size: 16, color: scheme.onSurfaceVariant);
      case MsgStatus.delivered:
        return Icon(Icons.done_all, size: 16, color: scheme.onSurfaceVariant);
      case MsgStatus.read:
        return Icon(Icons.done_all, size: 16, color: scheme.secondary);
      case MsgStatus.failed:
        return Icon(Icons.error_outline_rounded, size: 16, color: scheme.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasUnread = chatModel.unread > 0;
    final kindIcon = _kindIcon();
    final tick = _tick(scheme);

    return Column(
      children: [
        ListTile(
          leading: FireflyAvatar(
            id: chatModel.id ?? chatModel.name ?? '',
            name: chatModel.name ?? '',
            bytes: chatModel.avatar,
            group: chatModel.isGroup ?? false,
            online: chatModel.online,
            size: 60,
          ),

          title: Row(
            children: [
              Flexible(
                child: Text(
                  chatModel.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (chatModel.muted)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(Icons.volume_off_rounded, size: 15, color: scheme.onSurfaceVariant),
                ),
            ],
          ),

          subtitle: Row(
            children: [
              if (tick != null) ...[tick, const SizedBox(width: 3)],
              if (kindIcon != null) ...[
                Icon(kindIcon, size: 15, color: scheme.onSurfaceVariant),
                const SizedBox(width: 3),
              ],
              Expanded(
                child: Text(
                  chatModel.currentMessage ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: hasUnread ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
            ],
          ),

          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                chatModel.time ?? '',
                style: TextStyle(
                  fontSize: 12,
                  color: hasUnread && !chatModel.muted ? scheme.secondary : scheme.onSurfaceVariant,
                ),
              ),
              if (hasUnread) ...[
                const SizedBox(height: 4),
                Container(
                  constraints: const BoxConstraints(minWidth: 22),
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: chatModel.muted ? scheme.onSurfaceVariant : scheme.secondary,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    chatModel.unread > 99 ? '99+' : '${chatModel.unread}',
                    style: TextStyle(
                      color: scheme.onSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        const Padding(
          padding: EdgeInsets.only(right: 20, left: 80),
          child: Divider(thickness: 1.5),
        ),
      ],
    );
  }
}
