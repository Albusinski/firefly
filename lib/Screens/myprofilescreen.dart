import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:firefly/CustomUI/Avatar.dart';
import 'package:firefly/CustomUI/Dialogs.dart';
import 'package:firefly/Services/Format.dart';
import 'package:firefly/data/providers.dart';

Uint8List? readAvatar(String? path) {
  if (path == null) return null;
  try {
    return File(path).readAsBytesSync();
  } catch (_) {
    return null;
  }
}

/// Zapisuje wartosc profilu i od razu rozsyla ja polaczonym osobom.
Future<void> setProfilePref(WidgetRef ref, String key, String value) async {
  await ref.read(dbProvider).setPref(key, value);
  await ref.read(messengerProvider.notifier).broadcastHello();
}

Future<void> pickAvatar(WidgetRef ref, String? old) async {
  final x = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 256,
    maxHeight: 256,
    imageQuality: 72,
  );
  if (x == null) return;
  final dir = await getApplicationSupportDirectory();
  final dest = '${dir.path}/avatar_${nowMs()}.jpg';
  await File(x.path).copy(dest);
  if (old != null) {
    try {
      await File(old).delete();
    } catch (_) {}
  }
  await setProfilePref(ref, 'avatarPath', dest);
}

Future<void> removeAvatar(WidgetRef ref, String? path) async {
  await setProfilePref(ref, 'avatarPath', '');
  if (path != null) {
    try {
      await File(path).delete();
    } catch (_) {}
  }
}

/// Arkusz "zmień / usuń zdjęcie" - uzywany tez z kafelka w ustawieniach.
Future<void> showAvatarSheet(BuildContext context, WidgetRef ref, String? current) {
  return showActionSheet(context, [
    SheetAction(
      icon: Icons.photo_library_rounded,
      label: 'Choose photo',
      onTap: () => pickAvatar(ref, current),
    ),
    if (current != null)
      SheetAction(
        icon: Icons.delete_outline_rounded,
        label: 'Remove photo',
        destructive: true,
        onTap: () => removeAvatar(ref, current),
      ),
  ]);
}

Future<void> editUsername(BuildContext context, WidgetRef ref, String current) async {
  final v = await showTextPrompt(context, title: 'Username', initial: current, hint: 'How others see you');
  if (v != null) await setProfilePref(ref, 'username', v);
}

class MyProfileScreen extends ConsumerWidget {
  const MyProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final s = ref.watch(appSettingsProvider);
    final myId = ref.watch(messengerProvider.select((m) => m.myId));
    final avatar = readAvatar(s.avatarPath);

    return Scaffold(
      appBar: AppBar(
        title: const Text("Profile"),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const SizedBox(height: 20),
            Center(
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => showAvatarSheet(context, ref, s.avatarPath),
                child: Stack(
                  children: [
                    FireflyAvatar(id: myId, name: s.username, bytes: avatar, size: 140),
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: scheme.secondary,
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.surface, width: 3),
                        ),
                        child: Icon(Icons.photo_camera_rounded, size: 18, color: scheme.onSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            InkWell(
              onTap: () => editUsername(context, ref, s.username),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        s.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.edit_rounded, size: 18, color: scheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
            InkWell(
              onTap: () async {
                final v = await showTextPrompt(
                  context,
                  title: 'Bio',
                  initial: s.bio,
                  hint: 'Say something about yourself',
                  maxLength: 120,
                  maxLines: 3,
                  allowEmpty: true,
                );
                if (v != null) await setProfilePref(ref, 'bio', v);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 8),
                child: Text(
                  s.bio.isEmpty ? 'Add a bio' : s.bio,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: s.bio.isEmpty ? scheme.onSurfaceVariant.withValues(alpha: 0.6) : scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),

            // --- FIREFLY ID ---
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 8, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "FIREFLY ID",
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            myId.isEmpty ? '…' : groupedId(myId),
                            style: const TextStyle(fontSize: 16, letterSpacing: 0.8, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: myId.isEmpty
                          ? null
                          : () {
                        Clipboard.setData(ClipboardData(text: myId));
                        showToast(context, 'FIREFLY ID copied');
                      },
                    ),
                  ],
                ),
              ),
            ),

            // --- QR ---
            Card(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  children: [
                    if (myId.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: QrImageView(
                          data: 'firefly://id/$myId?name=${Uri.encodeComponent(s.username)}',
                          size: 200,
                          padding: EdgeInsets.zero,
                          backgroundColor: Colors.white,
                          eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF0E0E11)),
                          dataModuleStyle: const QrDataModuleStyle(
                            dataModuleShape: QrDataModuleShape.square,
                            color: Color(0xFF0E0E11),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Text(
                        'This code identifies your device. Friends can compare the ID to verify they are really talking to you.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, height: 1.45, color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
