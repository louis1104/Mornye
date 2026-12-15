import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/batch_track_actions.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

const _loudnessScanPageSize = 200;

/// Every song of the Library that has no ReplayGain tags yet, downloads and
/// scanned files. Songs on a network server are left out: their files cannot
/// be tagged from here.
Future<List<UnifiedLibraryItem>> loadLibraryItemsWithoutReplayGain({
  required bool includeLocal,
}) async {
  final items = <UnifiedLibraryItem>[];
  QueueLibraryDbCursor? cursor;
  for (var offset = 0; ; offset += _loudnessScanPageSize) {
    final page = await LibraryDatabase.instance.getQueueTrackPageResult(
      QueueLibraryDbQuery(
        combineAlbumSources: true,
        limit: _loudnessScanPageSize,
        offset: offset,
        filterMode: 'all',
        metadata: 'missing-replaygain',
        sortMode: 'latest',
        includeLocal: includeLocal,
        excludeNetwork: true,
        cursor: cursor,
      ),
    );
    for (final row in page.rows) {
      final source = row['source'] as String? ?? '';
      final json = Map<String, dynamic>.from(row['item'] as Map);
      if (source == 'local') {
        items.add(
          UnifiedLibraryItem.fromLocalLibrary(LocalLibraryItem.fromJson(json)),
        );
      } else if (source == 'downloaded') {
        items.add(
          UnifiedLibraryItem.fromDownloadHistory(
            DownloadHistoryItem.fromJson(json),
          ),
        );
      }
    }
    if (page.rows.length < _loudnessScanPageSize) break;
    cursor = page.nextCursor;
  }
  return items;
}

/// Measures the loudness of every song without ReplayGain tags and writes
/// the tags, so volume normalization has a level for each of them. The audio
/// is not touched: only the tag changes, and the player turns the song down
/// to the chosen level. Turns normalization on, and tagging of new downloads.
Future<void> runLibraryLoudnessScan(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final settings = container.read(settingsProvider);
  final items = await loadLibraryItemsWithoutReplayGain(
    includeLocal: settings.localLibraryEnabled,
  );
  if (!context.mounted) return;
  if (items.isEmpty) {
    showAppSnackBar(context, content: Text(context.l10n.libraryLoudnessDone));
    return;
  }
  final notifier = container.read(settingsProvider.notifier);
  if (!settings.playbackNormalization) {
    notifier.setPlaybackNormalization(true);
  }
  if (!settings.embedReplayGain) notifier.setEmbedReplayGain(true);
  await runBatchReplayGain(context, items, onExitSelectionMode: () {});
}
