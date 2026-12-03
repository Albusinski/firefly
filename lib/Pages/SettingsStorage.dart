import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/data/StorageService.dart';
import 'package:firefly/data/providers.dart';

class SettingsStorage extends ConsumerStatefulWidget {
  const SettingsStorage({super.key});

  @override
  ConsumerState<SettingsStorage> createState() => _SettingsStorageState();
}

class _SettingsStorageState extends ConsumerState<SettingsStorage> {
  static final int _maxAgeDays = StorageService.maxAge.inDays;

  String _fmt(int bytes) {
    if (bytes < 1024) return "$bytes B";
    if (bytes < 1024 * 1024) return "${(bytes / 1024).toStringAsFixed(1)} KB";
    if (bytes < 1024 * 1024 * 1024) {
      return "${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB";
    }
    return "${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB";
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _purgeExpired() async {
    final n = await ref.read(storageProvider).purgeExpired();
    ref.invalidate(storageUsageProvider);
    if (!mounted) return;
    _toast(n == 0 ? "Nothing to remove" : "Removed $n files");
  }

  Future<void> _clearCache() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Clear cached files?"),
        content: const Text(
          "Photos, videos and files from your chats are removed from this device. "
              "Messages stay, and files you saved to Downloads are not touched.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text("Clear"),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final n = await ref.read(storageProvider).clearCache();
    ref.invalidate(storageUsageProvider);
    if (!mounted) return;
    _toast("Cleared $n files");
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final usage = ref.watch(storageUsageProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text("Storage"),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            // --- KARTA Z ZAJĘTOŚCIĄ ---
            usage.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Padding(
                padding: const EdgeInsets.all(24),
                child: Text('$e'),
              ),
              data: (u) {
                final total = u.total;
                final cats = [
                  (Icons.photo_rounded, "Photos", u.images, u.imageCount),
                  (Icons.videocam_rounded, "Videos", u.videos, u.videoCount),
                  (Icons.insert_drive_file_rounded, "Files", u.files, u.fileCount),
                ];
                return _UsageCard(
                  total: _fmt(total),
                  totalCount: u.cachedCount,
                  rows: [
                    for (final c in cats)
                      _UsageRow(
                        icon: c.$1,
                        name: c.$2,
                        size: _fmt(c.$3),
                        count: c.$4,
                        fraction: total == 0 ? 0 : c.$3 / total,
                      ),
                  ],
                );
              },
            ),

            // --- AKCJE ---
            ListTile(
              leading: const Icon(Icons.auto_delete_rounded),
              title: Text("Remove files older than $_maxAgeDays days"),
              subtitle: const Text("Runs automatically. Messages stay."),
              onTap: _purgeExpired,
            ),
            ListTile(
              leading: Icon(Icons.delete_sweep_rounded, color: scheme.error),
              title: Text(
                "Clear cache now",
                style: TextStyle(color: scheme.error),
              ),
              subtitle: const Text("Deletes every cached file on this device"),
              onTap: _clearCache,
            ),

            // --- NOTKA ---
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: Text(
                "Received and sent files are temporary. They are deleted $_maxAgeDays days after arrival. "
                    "Anything you save with “Save to device” lives in Downloads/Firefly and is never removed by Firefly.",
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UsageRow {
  final IconData icon;
  final String name;
  final String size;
  final int count;
  final double fraction;
  const _UsageRow({
    required this.icon,
    required this.name,
    required this.size,
    required this.count,
    required this.fraction,
  });
}

class _UsageCard extends StatelessWidget {
  const _UsageCard({
    required this.total,
    required this.totalCount,
    required this.rows,
  });

  final String total;
  final int totalCount;
  final List<_UsageRow> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              total,
              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700),
            ),
            Text(
              "$totalCount cached files",
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(r.icon, size: 20, color: scheme.primary),
                        const SizedBox(width: 10),
                        Expanded(child: Text(r.name)),
                        Text(
                          "${r.size} · ${r.count}",
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: r.fraction,
                        minHeight: 6,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}