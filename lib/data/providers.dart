import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:firefly/Model/models.dart';
import 'package:firefly/data/app_settings.dart';
import 'package:firefly/data/db/database.dart';
import 'package:firefly/data/messenger.dart';
import 'package:firefly/data/p2p/p2p_client.dart';
import 'package:firefly/data/StorageService.dart';

/// Jedna baza dla całej aplikacji
final dbProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// Cienki wrapper na kanał platformowy (Kotlin: Wi-Fi Direct, gniazda, szyfrowanie, audio)
final p2pProvider = Provider<P2pClient>((ref) => P2pClient());

final chatsProvider = StreamProvider<List<ChatListItem>>(
      (ref) => ref.watch(dbProvider).watchChats(),
);

final contactsProvider = StreamProvider<List<ContactRow>>(
      (ref) => ref.watch(dbProvider).watchContacts(),
);

final contactProvider = StreamProvider.autoDispose.family<ContactRow?, String>(
      (ref, id) => ref.watch(dbProvider).watchContact(id),
);

final conversationProvider = StreamProvider.autoDispose.family<ConversationRow?, String>(
      (ref, id) => ref.watch(dbProvider).watchConversation(id),
);

final messagesProvider = StreamProvider.family<List<MessageRow>, String>(
      (ref, convId) => ref.watch(dbProvider).watchMessages(convId),
);

final membersProvider = StreamProvider.autoDispose.family<List<MemberRow>, String>(
      (ref, id) => ref.watch(dbProvider).watchMembers(id),
);

final mediaProvider = StreamProvider.autoDispose.family<List<MessageRow>, String>(
      (ref, id) => ref.watch(dbProvider).watchMedia(id),
);

final filesProvider = StreamProvider.autoDispose.family<List<MessageRow>, String>(
      (ref, id) => ref.watch(dbProvider).watchFiles(id),
);

/// Prefs = tabela klucz→tekst (np. nazwa urządzenia, username, bio)
final prefsProvider = StreamProvider<Map<String, String>>(
      (ref) => ref.watch(dbProvider).watchPrefs(),
);

/// Profil i wygląd (username, bio, avatar, rozmiar tekstu, tło)
final appSettingsProvider = Provider<AppSettings>((ref) {
  final v = ref.watch(prefsProvider).value;
  return v == null ? const AppSettings() : AppSettings.from(v);
});

final deviceNameProvider = Provider<String>(
      (ref) => ref.watch(prefsProvider).value?['deviceName'] ?? '',
);

final storageProvider = Provider<StorageService>(
      (ref) => StorageService(ref.watch(dbProvider), ref.watch(p2pProvider)),
);

final storageUsageProvider = FutureProvider.autoDispose<StorageUsage>(
      (ref) => ref.watch(storageProvider).usage(),
);

/// Mózg aplikacji: połączenia, protokół, dostarczanie, grupy, rozmowy.
final messengerProvider = NotifierProvider<Messenger, MessengerState>(Messenger.new);

/// Postęp transferów plików (id wiadomości -> postęp). Osobno, żeby tykanie przebudowywało tylko dymki.
class TransfersNotifier extends Notifier<Map<String, TransferProgress>> {
  @override
  Map<String, TransferProgress> build() => const {};

  void put(String id, TransferProgress p) => state = {...state, id: p};

  void remove(String id) {
    if (!state.containsKey(id)) return;
    final n = {...state};
    n.remove(id);
    state = n;
  }
}

final transfersProvider = NotifierProvider<TransfersNotifier, Map<String, TransferProgress>>(TransfersNotifier.new);
