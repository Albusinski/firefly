import 'dart:async';

import 'package:firefly/Model/models.dart';
import 'package:firefly/data/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class NoticeOverlay extends ConsumerStatefulWidget {
  const NoticeOverlay({super.key});

  @override
  ConsumerState<NoticeOverlay> createState() => _NoticeOverlayState();
}

class _NoticeOverlayState extends ConsumerState<NoticeOverlay> {
  AppNotice? _notice;
  Timer? _timer;
  bool _visible = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _show(AppNotice notice) {
    _timer?.cancel();

    setState(() {
      _notice = notice;
      _visible = true;
    });

    _timer = Timer(const Duration(seconds: 4), _hide);
  }

  void _hide() {
    if (!mounted) return;

    setState(() => _visible = false);
    ref.read(messengerProvider.notifier).clearNotice();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AppNotice?>(
      messengerProvider.select((m) => m.notice),
          (_, next) {
        if (next != null) _show(next);
      },
    );

    final notice = _notice;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: !_visible,
        child: AnimatedSlide(
          offset: _visible ? Offset.zero : const Offset(0, -1.5),
          duration: const Duration(milliseconds: 200),
          child: notice == null
              ? const SizedBox.shrink()
              : SafeArea(
            child: GestureDetector(
              onTap: _hide,
              child: Container(
                margin: const EdgeInsets.all(14),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme
                      .of(context)
                      .colorScheme
                      .surface,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 15,
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      notice.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(notice.body),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}