import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/CustomUI/Dialogs.dart';
import 'package:firefly/Model/models.dart';
import 'package:firefly/Services/Format.dart';
import 'package:firefly/data/db/database.dart';
import 'package:firefly/data/providers.dart';

/// Kopiuje zalaczony plik do Downloads/Firefly (zostaje na stale, nigdy nie jest czyszczony).
Future<void> saveToDevice(BuildContext context, WidgetRef ref, MessageRow m) async {
  try {
    await ref.read(storageProvider).export(m);
    if (context.mounted) showToast(context, 'Saved to Downloads/Firefly');
  } catch (e) {
    if (context.mounted) showToast(context, 'Could not save the file');
  }
}

/// Przeglądarka zdjęć z danej rozmowy: przesuwanie, zoom, zapis na urządzenie.
class ImageViewerScreen extends ConsumerStatefulWidget {
  const ImageViewerScreen({super.key, required this.convId, required this.messageId});

  final String convId;
  final String messageId;

  @override
  ConsumerState<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends ConsumerState<ImageViewerScreen> {
  PageController? _pc;
  int _index = 0;
  bool _chrome = true;

  @override
  void dispose() {
    _pc?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = ref.watch(mediaProvider(widget.convId));
    final pad = MediaQuery.paddingOf(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: media.when(
        loading: () => const SizedBox.expand(),
        error: (e, _) => Center(child: Text('$e', style: const TextStyle(color: Colors.white))),
        data: (all) {
          // od najstarszego do najnowszego, tylko zdjecia
          final items = all.where((m) => m.kind == MsgKind.image.index).toList().reversed.toList();
          if (items.isEmpty) {
            return const Center(child: Text('Nothing to show', style: TextStyle(color: Colors.white70)));
          }
          if (_pc == null) {
            final start = items.indexWhere((m) => m.id == widget.messageId);
            _index = start < 0 ? items.length - 1 : start;
            _pc = PageController(initialPage: _index);
          }
          final ci = _index < 0 ? 0 : (_index >= items.length ? items.length - 1 : _index);
          final cur = items[ci];

          return Stack(
            children: [
              PageView.builder(
                controller: _pc,
                itemCount: items.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) {
                  final m = items[i];
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _chrome = !_chrome),
                    child: InteractiveViewer(
                      minScale: 1,
                      maxScale: 5,
                      child: Center(
                        child: m.localPath == null
                            ? const SizedBox.shrink()
                            : Image.file(
                          File(m.localPath!),
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.broken_image_rounded,
                            color: Colors.white38,
                            size: 48,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !_chrome,
                  child: AnimatedOpacity(
                    opacity: _chrome ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(8, pad.top + 4, 8, 0),
                      child: Row(
                        children: [
                          IconButton(
                            color: Colors.white,
                            icon: const Icon(Icons.arrow_back),
                            onPressed: () => Navigator.pop(context),
                          ),
                          const Spacer(),
                          IconButton(
                            color: Colors.white,
                            icon: const Icon(Icons.download_rounded),
                            onPressed: () => saveToDevice(context, ref, cur),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _chrome ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Padding(
                      padding: EdgeInsets.only(bottom: pad.bottom + 18),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${ci + 1} / ${items.length}  ·  ${formatDate(cur.createdAt)}  ·  ${formatBytes(cur.fileSize)}',
                            style: const TextStyle(fontSize: 12.5, color: Colors.white70),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
