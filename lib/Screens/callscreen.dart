import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/CustomUI/Avatar.dart';
import 'package:firefly/Model/models.dart';
import 'package:firefly/Services/Format.dart';
import 'package:firefly/data/providers.dart';

/// Rozmowa głosowa: dzwonienie, przychodzące, aktywna (wyciszenie, głośnik, zakończ).
class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({super.key});

  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends ConsumerState<CallScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(messengerProvider).call.phase == CallPhase.idle) _leave();
    });
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _leave() {
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final call = ref.watch(messengerProvider.select((m) => m.call));
    final msgr = ref.read(messengerProvider.notifier);
    final contact = ref.watch(contactProvider(call.peerId)).value;
    final name = (contact?.username.isNotEmpty ?? false) ? contact!.username : 'FF-${shortId(call.peerId)}';

    ref.listen<CallPhase>(messengerProvider.select((m) => m.call.phase), (_, next) {
      if (next == CallPhase.idle && mounted) _leave();
    });

    final active = call.phase == CallPhase.active;
    final incoming = call.phase == CallPhase.incoming;
    final ringColor = active ? Colors.green : scheme.secondary;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 36),
          child: Column(
            children: [
              Text(
                incoming ? 'Incoming voice call' : 'Voice call',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              SizedBox(
                width: 300,
                height: 300,
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, _) => Stack(
                    alignment: Alignment.center,
                    children: [
                      for (int i = 0; i < 3; i++) _wave((_pulse.value + i / 3) % 1.0, 300, ringColor),
                      FireflyAvatar(
                        id: call.peerId,
                        name: name,
                        bytes: contact?.avatar,
                        size: 130,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              if (active)
                StreamBuilder<int>(
                  stream: Stream<int>.periodic(const Duration(seconds: 1), (i) => i),
                  builder: (context, _) => Text(
                    formatDuration(Duration(milliseconds: nowMs() - call.startedAtMs)),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.green),
                  ),
                )
              else
                Text(
                  incoming ? 'Direct Wi-Fi link, encrypted' : 'Ringing…',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              const Spacer(),
              if (incoming)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CallButton(
                      icon: Icons.call_end_rounded,
                      label: 'Decline',
                      bg: scheme.error,
                      fg: Colors.white,
                      onTap: msgr.rejectCall,
                    ),
                    _CallButton(
                      icon: Icons.call_rounded,
                      label: 'Accept',
                      bg: Colors.green,
                      fg: Colors.white,
                      onTap: msgr.acceptCall,
                    ),
                  ],
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CallButton(
                      icon: call.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                      label: call.muted ? 'Unmute' : 'Mute',
                      bg: call.muted ? scheme.onSurface : scheme.surfaceContainerHighest,
                      fg: call.muted ? scheme.surface : scheme.onSurface,
                      onTap: active ? msgr.toggleMute : null,
                    ),
                    _CallButton(
                      icon: Icons.call_end_rounded,
                      label: 'End',
                      bg: scheme.error,
                      fg: Colors.white,
                      size: 78,
                      onTap: msgr.endCall,
                    ),
                    _CallButton(
                      icon: call.speaker ? Icons.volume_up_rounded : Icons.volume_down_rounded,
                      label: 'Speaker',
                      bg: call.speaker ? scheme.onSurface : scheme.surfaceContainerHighest,
                      fg: call.speaker ? scheme.surface : scheme.onSurface,
                      onTap: active ? msgr.toggleSpeaker : null,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wave(double t, double maxSize, Color color) {
    const base = 130.0;
    final d = base + (maxSize - base) * t;
    return Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color.withValues(alpha: (1 - t) * 0.5), width: 2),
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
    this.size = 68,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkResponse(
            onTap: onTap,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
              child: Icon(icon, color: fg, size: size * 0.42),
            ),
          ),
          const SizedBox(height: 10),
          Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
