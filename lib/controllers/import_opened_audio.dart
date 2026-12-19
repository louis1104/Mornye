import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/library_re_enrich_all.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final _log = AppLogger('ImportOpenedAudio');

/// The folders holding [files] that no enabled Library folder covers yet.
/// Files that are not plain paths (content links) have no folder to add.
List<String> foldersToAddForFiles(
  Iterable<String> files,
  Iterable<String> sourcePaths, {
  Iterable<String> ignoredRoots = const [],
}) {
  final folders = <String>{};
  for (final file in files) {
    if (file.contains('://') || !p.isAbsolute(file)) continue;
    if (ignoredRoots.any((root) => p.isWithin(root, file))) continue;
    final covered = sourcePaths.any(
      (source) => p.equals(source, file) || p.isWithin(source, file),
    );
    if (!covered) folders.add(p.dirname(file));
  }
  return folders.toList(growable: false);
}

/// Adds songs the user opened by hand to the Library and fills the tags they
/// lack from the metadata sources. Matches that are not certain are left
/// alone, and every write can be undone from the re-enrich history.
Future<void> importOpenedAudio(Ref ref, Iterable<String> files) async {
  try {
    final paths = files.toList(growable: false);
    if (paths.isEmpty) return;
    final library = ref.read(localLibraryProvider.notifier);
    if (!ref.read(settingsProvider).localLibraryEnabled) {
      ref.read(settingsProvider.notifier).setLocalLibraryEnabled(true);
    }
    final ignored = <String>[];
    for (final dir in [getTemporaryDirectory, getApplicationSupportDirectory]) {
      try {
        ignored.add((await dir()).path);
      } on Object {
        // No such folder on this platform.
      }
    }
    final sources = ref.read(localLibraryProvider).sources;
    final enabled = [
      for (final source in sources)
        if (source.enabled) source,
    ];
    final folders = foldersToAddForFiles(paths, [
      for (final source in enabled) source.path,
    ], ignoredRoots: ignored);
    final toScan = <String>{};
    for (final folder in folders) {
      final added = await library.addSource(path: folder, displayName: folder);
      toScan.add(added.id);
    }
    for (final source in enabled) {
      if (paths.any(
        (file) => p.equals(source.path, file) || p.isWithin(source.path, file),
      )) {
        toScan.add(source.id);
      }
    }
    for (final id in toScan) {
      await library.startSourceScan(
        id,
        notify: false,
        waitForCurrentScan: true,
      );
    }
    await _enrichImported(ref, paths.toSet());
  } catch (error, stack) {
    _log.e('Could not import opened audio', error, stack);
  }
}

Future<void> _enrichImported(Ref ref, Set<String> paths) async {
  final all = await loadReEnrichableLibraryItems(includeLocal: true);
  final imported = [
    for (final item in all)
      if (paths.contains(item.filePath) && item.localItem != null)
        item.localItem!,
  ];
  if (imported.isEmpty) return;
  final runner = BatchReEnrichRunner(
    beginPhase: () async {
      final settings = ref.read(settingsProvider);
      await ref
          .read(settingsProvider.notifier)
          .syncLyricsSettingsToBackend(settings: settings);
      return settings;
    },
  );
  const selection = ReEnrichFieldSelection(
    mode: ReEnrichBatchMode.missingOnly,
  );
  final previews = await runner.preview(
    imported,
    selection,
    shouldStop: () => !ref.mounted,
    onProgress: (_, _) {},
  );
  final sure = [
    for (final preview in previews)
      if (preview.changes.isNotEmpty &&
          (preview.match == ReEnrichMatch.exact ||
              preview.match == ReEnrichMatch.strong))
        preview,
  ];
  if (sure.isEmpty || !ref.mounted) return;
  await runner.apply(
    sure,
    shouldStop: () => !ref.mounted,
    onProgress: (_, _) {},
  );
  if (!ref.mounted) return;
  final library = ref.read(localLibraryProvider.notifier);
  for (final source in ref.read(localLibraryProvider).sources) {
    if (paths.any((file) => p.isWithin(source.path, file))) {
      await library.startSourceScan(
        source.id,
        notify: false,
        waitForCurrentScan: true,
      );
    }
  }
}
