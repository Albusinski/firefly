import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/Model/models.dart';
import 'package:firefly/data/db/database.dart';
import 'package:firefly/data/providers.dart';
import 'package:firefly/data/messenger.dart';
import 'package:firefly/Screens/imageviewerscreen.dart';

class MessageBubble extends ConsumerWidget {
  const MessageBubble({
    super.key,
    required this.m,
    required this.first,
    required this.isGroup,
    required this.senderName,
    this.onLongPress,
  });

  final MessageRow m;
  final bool first;
  final bool isGroup;
  final String senderName;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;

    final kind = enumAt(MsgKind.values, m.kind);
    final outgoing = m.outgoing;

    if (kind == MsgKind.call) {
      return _CallChip(m: m);
    }

    final maxWidth = MediaQuery.sizeOf(context).width * 0.78;

    const radius = Radius.circular(19);
    const tightRadius = Radius.circular(6);

    final borderRadius = BorderRadius.only(
      topLeft: !outgoing && !first ? tightRadius : radius,
      topRight: outgoing && !first ? tightRadius : radius,
      bottomLeft: outgoing ? radius : tightRadius,
      bottomRight: outgoing ? tightRadius : radius,
    );

    final media = kind == MsgKind.image || kind == MsgKind.video;

    final foreground = outgoing
        ? cs.onPrimary
        : cs.onSurface;

    final metaColor = outgoing
        ? cs.onPrimary.withValues(alpha: 0.65)
        : cs.onSurfaceVariant;

    final readColor = outgoing
        ? cs.onPrimary
        : cs.primary;

    Widget content;

    switch (kind) {
      case MsgKind.text:
        content = _TextContent(
          m: m,
          foreground: foreground,
          metaColor: metaColor,
          readColor: readColor,
        );

      case MsgKind.image:
        content = _ImageContent(m: m);

      case MsgKind.video:
        content = _VideoContent(m: m);

      case MsgKind.file:
        content = _FileContent(
          m: m,
          foreground: foreground,
          metaColor: metaColor,
          readColor: readColor,
        );

      case MsgKind.call:
        content = const SizedBox.shrink();
    }

    final inner = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isGroup && !outgoing && first)
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 9, 13, 3),
            child: Text(
              senderName,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _senderColor(m.senderId, cs),
              ),
            ),
          ),
        content,
      ],
    );

    return Padding(
      padding: EdgeInsets.only(top: first ? 8 : 2),
      child: Align(
        alignment: outgoing
            ? Alignment.centerRight
            : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: GestureDetector(
            onLongPress: onLongPress,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: media
                    ? Colors.transparent
                    : outgoing
                    ? cs.primary
                    : cs.surfaceContainerHighest,
                borderRadius: borderRadius,
                border: !outgoing && !media
                    ? Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.5),
                  width: 0.7,
                )
                    : null,
              ),
              child: ClipRRect(
                borderRadius: borderRadius,
                child: inner,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _senderColor(String id, ColorScheme cs) {
    final colors = [
      cs.primary,
      cs.tertiary,
      cs.secondary,
      cs.error,
      cs.inversePrimary,
    ];

    return colors[id.hashCode.abs() % colors.length];
  }
}

class _MessageMeta extends ConsumerWidget {
  const _MessageMeta({
    required this.m,
    required this.color,
    required this.readColor,
  });

  final MessageRow m;
  final Color color;
  final Color readColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = enumAt(MsgStatus.values, m.status);

    Widget? indicator;

    if (m.outgoing) {
      switch (status) {
        case MsgStatus.queued:
        case MsgStatus.sending:
          indicator = Icon(
            Icons.schedule_rounded,
            size: 13,
            color: color,
          );

        case MsgStatus.sent:
          indicator = Icon(
            Icons.check_rounded,
            size: 14,
            color: color,
          );

        case MsgStatus.delivered:
          indicator = Icon(
            Icons.done_all_rounded,
            size: 15,
            color: color,
          );

        case MsgStatus.read:
          indicator = Icon(
            Icons.done_all_rounded,
            size: 15,
            color: readColor,
          );

        case MsgStatus.failed:
          indicator = Icon(
            Icons.error_outline_rounded,
            size: 15,
            color: Theme.of(context).colorScheme.error,
          );
      }
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _formatClock(m.createdAt),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: color,
            fontFeatures: const [
              FontFeature.tabularFigures(),
            ],
          ),
        ),
        if (indicator != null) ...[
          const SizedBox(width: 4),
          indicator,
        ],
      ],
    );
  }
}

class _TextContent extends StatelessWidget {
  const _TextContent({
    required this.m,
    required this.foreground,
    required this.metaColor,
    required this.readColor,
  });

  final MessageRow m;
  final Color foreground;
  final Color metaColor;
  final Color readColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 8, 11, 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            m.body,
            style: TextStyle(
              color: foreground,
              fontSize: 15,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 3),
          Align(
            alignment: Alignment.centerRight,
            child: _MessageMeta(
              m: m,
              color: metaColor,
              readColor: readColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _TransferRing extends StatelessWidget {
  const _TransferRing({
    required this.fraction,
    required this.color,
    this.onCancel,
  });

  final double fraction;
  final Color color;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onCancel,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: fraction <= 0 ? null : fraction,
                strokeWidth: 2.6,
                color: color,
                backgroundColor: color.withValues(alpha: 0.22),
              ),
            ),
            Icon(
              Icons.close_rounded,
              size: 18,
              color: color,
            ),
          ],
        ),
      ),
    );
  }
}

class _DarkMeta extends StatelessWidget {
  const _DarkMeta({required this.m});

  final MessageRow m;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.52),
        borderRadius: BorderRadius.circular(12),
      ),
      child: _MessageMeta(
        m: m,
        color: Colors.white70,
        readColor: Colors.white,
      ),
    );
  }
}

class _ImageContent extends ConsumerWidget {
  const _ImageContent({required this.m});

  final MessageRow m;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;

    final cache = enumAt(CacheState.values, m.cacheState);

    final progress = ref.watch(
      transfersProvider.select((transfers) => transfers[m.id]),
    );

    final width = math.min(
      MediaQuery.sizeOf(context).width * 0.78,
      280.0,
    );

    final ratio = m.width > 0 && m.height > 0
        ? (m.width / m.height).clamp(0.6, 1.6).toDouble()
        : 1.0;

    final height = width / ratio;

    final localExists = m.localPath != null &&
        File(m.localPath!).existsSync();

    Widget body;

    if (cache == CacheState.ready && localExists) {
      body = GestureDetector(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ImageViewerScreen(
                convId: m.conversationId,
                messageId: m.id,
              ),
            ),
          );
        },
        child: Image.file(
          File(m.localPath!),
          width: width,
          height: height,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) {
            return _placeholder(
              context,
              width,
              height,
              Icons.broken_image_outlined,
              'Image unavailable',
            );
          },
        ),
      );
    } else if (cache == CacheState.expired) {
      body = _placeholder(
        context,
        width,
        height,
        Icons.hourglass_disabled_rounded,
        m.exportedUri != null
            ? 'Saved to device'
            : 'Removed after 30 days',
      );
    } else if (cache == CacheState.failed ||
        cache == CacheState.cancelled) {
      body = _placeholder(
        context,
        width,
        height,
        Icons.cloud_off_rounded,
        'Transfer failed',
      );
    } else {
      body = _placeholder(
        context,
        width,
        height,
        Icons.image_rounded,
        '',
      );
    }

    return Stack(
      children: [
        body,

        if (progress != null)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.4),
              child: Center(
                child: _TransferRing(
                  fraction: progress.fraction,
                  color: Colors.white,
                  onCancel: () {
                    ref
                        .read(messengerProvider.notifier)
                        .cancelTransfer(m.id);
                  },
                ),
              ),
            ),
          ),

        Positioned(
          right: 8,
          bottom: 8,
          child: _DarkMeta(m: m),
        ),
      ],
    );
  }

  Widget _placeholder(
      BuildContext context,
      double width,
      double height,
      IconData icon,
      String label,
      ) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      width: width,
      height: height,
      color: cs.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 30,
            color: cs.onSurfaceVariant,
          ),
          if (label.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _VideoContent extends ConsumerWidget {
  const _VideoContent({required this.m});

  final MessageRow m;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;

    final cache = enumAt(CacheState.values, m.cacheState);

    final progress = ref.watch(
      transfersProvider.select((transfers) => transfers[m.id]),
    );

    final width = math.min(
      MediaQuery.sizeOf(context).width * 0.78,
      280.0,
    );

    final localExists = m.localPath != null &&
        File(m.localPath!).existsSync();

    final ready = cache == CacheState.ready && localExists ||
        cache == CacheState.expired && m.exportedUri != null;

    final failed = cache == CacheState.failed ||
        cache == CacheState.cancelled;

    return GestureDetector(
      onTap: ready
          ? () {
        ref.read(messengerProvider.notifier).openMessage(m);
      }
          : null,
      child: Container(
        width: width,
        height: width * 0.62,
        color: const Color(0xFF111114),
        child: Stack(
          children: [
            Center(
              child: progress != null
                  ? _TransferRing(
                fraction: progress.fraction,
                color: Colors.white,
                onCancel: () {
                  ref
                      .read(messengerProvider.notifier)
                      .cancelTransfer(m.id);
                },
              )
                  : Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: cs.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  ready
                      ? Icons.play_arrow_rounded
                      : failed
                      ? Icons.cloud_off_rounded
                      : Icons.videocam_rounded,
                  size: 30,
                  color: cs.onPrimary,
                ),
              ),
            ),

            Positioned(
              left: 12,
              right: 90,
              bottom: 10,
              child: Text(
                '${m.fileName ?? 'Video'} · ${_formatBytes(m.fileSize)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                ),
              ),
            ),

            Positioned(
              right: 8,
              bottom: 8,
              child: _DarkMeta(m: m),
            ),
          ],
        ),
      ),
    );
  }
}

class _FileContent extends ConsumerWidget {
  const _FileContent({
    required this.m,
    required this.foreground,
    required this.metaColor,
    required this.readColor,
  });

  final MessageRow m;
  final Color foreground;
  final Color metaColor;
  final Color readColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;

    final name = m.fileName ?? 'File';

    final cache = enumAt(CacheState.values, m.cacheState);

    final progress = ref.watch(
      transfersProvider.select((transfers) => transfers[m.id]),
    );

    final tint = _fileColor(name);

    final localExists = m.localPath != null &&
        File(m.localPath!).existsSync();

    final openable = cache == CacheState.ready && localExists ||
        cache == CacheState.expired && m.exportedUri != null;

    String subtitle;

    if (progress != null) {
      subtitle =
      '${_formatBytes(progress.bytes)} / ${_formatBytes(progress.total)}';
    } else if (cache == CacheState.expired) {
      subtitle = m.exportedUri != null
          ? '${_formatBytes(m.fileSize)} · Saved to device'
          : 'Removed after 30 days';
    } else if (cache == CacheState.failed ||
        cache == CacheState.cancelled) {
      subtitle = 'Transfer failed';
    } else if (cache == CacheState.transferring) {
      subtitle = 'Transferring...';
    } else {
      subtitle = _formatBytes(m.fileSize);
    }

    return GestureDetector(
      onTap: openable
          ? () {
        ref.read(messengerProvider.notifier).openMessage(m);
      }
          : null,
      child: SizedBox(
        width: math.min(
          MediaQuery.sizeOf(context).width * 0.78,
          280.0,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      _fileIcon(name),
                      color: tint,
                      size: 25,
                    ),
                  ),

                  const SizedBox(width: 12),

                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: foreground,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),

                        const SizedBox(height: 3),

                        Text(
                          subtitle,
                          style: TextStyle(
                            color: metaColor,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (progress != null) ...[
                    const SizedBox(width: 8),

                    _TransferRing(
                      fraction: progress.fraction,
                      color: foreground,
                      onCancel: () {
                        ref
                            .read(messengerProvider.notifier)
                            .cancelTransfer(m.id);
                      },
                    ),
                  ],
                ],
              ),

              const SizedBox(height: 5),

              Align(
                alignment: Alignment.centerRight,
                child: _MessageMeta(
                  m: m,
                  color: metaColor,
                  readColor: readColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CallChip extends StatelessWidget {
  const _CallChip({required this.m});

  final MessageRow m;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    final body = m.body;

    final failed = body.startsWith('Missed') ||
        body.contains('declined') ||
        body == 'No answer' ||
        body == 'Busy' ||
        body == 'Call failed' ||
        body == 'Call dropped';

    final color = failed ? cs.error : cs.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 9,
          ),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                m.outgoing
                    ? Icons.call_made_rounded
                    : Icons.call_received_rounded,
                size: 15,
                color: color,
              ),

              const SizedBox(width: 8),

              Flexible(
                child: Text(
                  body,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),

              const SizedBox(width: 8),

              Text(
                _formatClock(m.createdAt),
                style: TextStyle(
                  color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatClock(int milliseconds) {
  final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);

  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');

  return '$hour:$minute';
}

String _formatBytes(int bytes) {
  if (bytes < 0) return '0 B';

  if (bytes < 1024) {
    return '$bytes B';
  }

  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }

  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

IconData _fileIcon(String name) {
  final ext = name.split('.').last.toLowerCase();

  switch (ext) {
    case 'pdf':
      return Icons.picture_as_pdf_rounded;

    case 'doc':
    case 'docx':
    case 'odt':
      return Icons.description_rounded;

    case 'xls':
    case 'xlsx':
    case 'csv':
      return Icons.table_chart_rounded;

    case 'ppt':
    case 'pptx':
      return Icons.slideshow_rounded;

    case 'zip':
    case 'rar':
    case '7z':
    case 'tar':
      return Icons.folder_zip_rounded;

    case 'mp3':
    case 'wav':
    case 'flac':
    case 'ogg':
      return Icons.audio_file_rounded;

    case 'mp4':
    case 'mov':
    case 'mkv':
      return Icons.video_file_rounded;

    case 'jpg':
    case 'jpeg':
    case 'png':
    case 'gif':
    case 'webp':
      return Icons.image_rounded;

    default:
      return Icons.insert_drive_file_rounded;
  }
}

Color _fileColor(String name) {
  final ext = name.split('.').last.toLowerCase();

  switch (ext) {
    case 'pdf':
      return const Color(0xFFE45C55);

    case 'doc':
    case 'docx':
    case 'odt':
      return const Color(0xFF4385D5);

    case 'xls':
    case 'xlsx':
    case 'csv':
      return const Color(0xFF329B69);

    case 'ppt':
    case 'pptx':
      return const Color(0xFFE58B48);

    case 'zip':
    case 'rar':
    case '7z':
      return const Color(0xFFB18AE0);

    case 'mp3':
    case 'wav':
    case 'flac':
      return const Color(0xFFD16EAD);

    default:
      return const Color(0xFF8293A8);
  }
}