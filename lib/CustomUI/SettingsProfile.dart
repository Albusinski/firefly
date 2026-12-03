import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:firefly/CustomUI/Avatar.dart';
import 'package:firefly/Screens/myprofilescreen.dart';
import 'package:firefly/Services/Format.dart';
import 'package:firefly/data/providers.dart';

class SettingsProfile extends ConsumerWidget {
  const SettingsProfile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final s = ref.watch(appSettingsProvider);
    final myId = ref.watch(messengerProvider.select((m) => m.myId));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          InkWell(
            customBorder: const CircleBorder(),
            onTap: () => showAvatarSheet(context, ref, s.avatarPath),
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: FireflyAvatar(
                id: myId,
                name: s.username,
                bytes: readAvatar(s.avatarPath),
                size: 90,
              ),
            ),
          ),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Padding(
                padding: const EdgeInsets.all(8.0),
                child: Row(
                  spacing: 5,
                  children: [
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            onTap: () => editUsername(context, ref, s.username),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 5,
                              children: [
                                Flexible(
                                  child: Text(
                                    s.username.isEmpty ? "Nickname" : s.username,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 34),
                                  ),
                                ),
                                const Icon(Icons.edit),
                              ],
                            ),
                          ),
                          // Tap na ID otwiera profil z kodem QR
                          InkWell(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const MyProfileScreen()),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 6,
                                children: [
                                  Text(
                                    myId.isEmpty ? "…" : groupedId(myId),
                                    style: TextStyle(fontSize: 14, color: scheme.secondary),
                                  ),
                                  Icon(Icons.qr_code_2_rounded, size: 18, color: scheme.secondary),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
