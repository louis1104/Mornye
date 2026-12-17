import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/network_library_upload.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/premiumize_client.dart';
import 'package:mornye/services/premiumize_library_upload.dart';
import 'package:mornye/services/secure_storage_options.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('Premiumize');

/// Where this device keeps the account key. The key lives in the device's
/// secure storage only: never in the settings, a backup or a log.
abstract class PremiumizeKeyStore {
  Future<String?> read();
  Future<void> write(String key);
  Future<void> delete();
}

class SecurePremiumizeKeyStore implements PremiumizeKeyStore {
  const SecurePremiumizeKeyStore();

  static const _storage = FlutterSecureStorage(
    aOptions: secureStorageAndroidOptions,
    mOptions: secureStorageMacOsOptions,
  );
  static const _name = 'premiumize_api_key';

  @override
  Future<String?> read() async {
    try {
      final key = (await _storage.read(key: _name))?.trim();
      return key == null || key.isEmpty ? null : key;
    } catch (error) {
      _log.w('Could not read the Premiumize key: ${error.runtimeType}');
      return null;
    }
  }

  @override
  Future<void> write(String key) =>
      _storage.write(key: _name, value: key.trim());

  @override
  Future<void> delete() => _storage.delete(key: _name);
}

final premiumizeKeyStoreProvider = Provider<PremiumizeKeyStore>(
  (ref) => const SecurePremiumizeKeyStore(),
);

/// Every Library song that lives on this device, each as an item.
Future<List<UnifiedLibraryItem>> premiumizeUploadItems({
  required bool includeLocal,
}) async {
  final items = <UnifiedLibraryItem>[];
  QueueLibraryDbCursor? cursor;
  do {
    final page = await LibraryDatabase.instance.getQueueTrackPageResult(
      QueueLibraryDbQuery(
        combineAlbumSources: true,
        limit: 500,
        filterMode: 'all',
        sortMode: 'latest',
        includeLocal: includeLocal,
        excludeNetwork: true,
        cursor: cursor,
      ),
    );
    for (final row in page.rows) {
      final json = Map<String, dynamic>.from(row['item'] as Map);
      final source = row['source'] as String? ?? '';
      final item = source == 'local'
          ? UnifiedLibraryItem.fromLocalLibrary(LocalLibraryItem.fromJson(json))
          : source == 'downloaded'
          ? UnifiedLibraryItem.fromDownloadHistory(
              DownloadHistoryItem.fromJson(json),
            )
          : null;
      if (item != null) items.add(item);
    }
    cursor = page.rows.isEmpty ? null : page.nextCursor;
  } while (cursor != null);
  return networkUploadItems(items);
}

final premiumizeUploadProvider =
    NotifierProvider<PremiumizeUploadNotifier, PremiumizeUploadStatus?>(
      PremiumizeUploadNotifier.new,
    );

/// The upload that runs, or the last one until the next starts.
class PremiumizeUploadStatus {
  const PremiumizeUploadStatus(
    this.progress, {
    this.result,
    this.error,
    this.failures = const [],
  });

  final LinkOfflineProgress progress;

  /// How the run ended; null while it runs or when it failed as a whole.
  final NetworkUploadResult? result;

  /// Why the run stopped as a whole, such as a key the account refuses.
  final Object? error;

  /// Why single songs failed, the newest last.
  final List<String> failures;

  bool get running => result == null && error == null;
}

/// One upload at a time; leaving the screen keeps it running.
class PremiumizeUploadNotifier extends Notifier<PremiumizeUploadStatus?> {
  LinkOfflineCancel? _cancel;

  @override
  PremiumizeUploadStatus? build() {
    ref.onDispose(() => _cancel?.cancel());
    return null;
  }

  void cancel() => _cancel?.cancel();

  /// Uploads the songs of the Library that are on this device.
  Future<void> uploadLibrary({required String notificationTitle}) async {
    if (_cancel != null) return;
    final cancel = LinkOfflineCancel();
    _cancel = cancel;
    final notices = NotificationService();
    final settings = ref.read(settingsProvider);
    final queue = ref.read(downloadQueueProvider.notifier);
    state = const PremiumizeUploadStatus(
      LinkOfflineProgress(done: 0, total: 0, title: ''),
    );
    PremiumizeClient? client;
    PremiumizeLibraryUploader? uploader;
    var lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      final key = await ref.read(premiumizeKeyStoreProvider).read();
      if (key == null) {
        throw const PremiumizeException('No key is saved on this device');
      }
      client = PremiumizeClient(apiKey: key);
      await client.account();
      await notices.beginBackgroundWork(
        'premiumize_upload',
        title: notificationTitle,
      );
      final items = await premiumizeUploadItems(
        includeLocal: settings.localLibraryEnabled,
      );
      final songs = await networkUploadSongs(
        items,
        folderFor: (item) => queue.libraryFolderFor(item, settings),
      );
      uploader = PremiumizeLibraryUploader(client: client);
      final result = await uploader.upload(
        songs,
        cancel: cancel,
        onProgress: (progress) {
          final now = DateTime.now();
          final shown = state?.progress;
          if (ref.mounted &&
              (shown?.title != progress.title ||
                  shown?.done != progress.done ||
                  now.difference(lastProgressAt).inMilliseconds >= 250)) {
            lastProgressAt = now;
            state = PremiumizeUploadStatus(progress);
          }
        },
      );
      if (ref.mounted) {
        state = PremiumizeUploadStatus(
          LinkOfflineProgress(
            done: result.saved + result.skipped + result.failed,
            total: songs.length,
            title: '',
          ),
          result: result,
          failures: List.of(uploader.failures),
        );
      }
    } on Object catch (error) {
      _log.w('The Premiumize upload stopped: ${error.runtimeType}');
      if (ref.mounted) {
        state = PremiumizeUploadStatus(
          state?.progress ??
              const LinkOfflineProgress(done: 0, total: 0, title: ''),
          error: error,
          failures: List.of(uploader?.failures ?? const []),
        );
      }
    } finally {
      client?.close();
      try {
        await notices.endBackgroundWork('premiumize_upload');
      } finally {
        _cancel = null;
      }
    }
  }
}
