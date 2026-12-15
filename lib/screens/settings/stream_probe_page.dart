import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/stream_probe.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/settings_group.dart';

/// How many songs of the Library the test looks for.
const _probeSongs = 8;

/// Looks for a stream of some songs of the Library and reads each to its
/// end, so the person can see whether a streaming source gives the whole
/// song before anything else is built on it.
class StreamProbePage extends ConsumerStatefulWidget {
  const StreamProbePage({super.key});

  @override
  ConsumerState<StreamProbePage> createState() => _StreamProbePageState();
}

class _StreamProbePageState extends ConsumerState<StreamProbePage> {
  final _results = <StreamProbeResult>[];
  StreamProbe? _probe;
  bool _running = false;
  bool _empty = false;

  @override
  void dispose() {
    _probe?.close();
    super.dispose();
  }

  Future<List<StreamProbeTrack>> _sample() async {
    final page = await LibraryDatabase.instance.getQueueTrackPageResult(
      QueueLibraryDbQuery(
        combineAlbumSources: true,
        limit: 120,
        filterMode: 'all',
        sortMode: 'latest',
        includeLocal: ref.read(settingsProvider).localLibraryEnabled,
        excludeNetwork: true,
      ),
    );
    final tracks = <StreamProbeTrack>[];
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
      final track = item?.toTrack();
      if (track == null || track.duration < 60) continue;
      tracks.add(
        StreamProbeTrack(
          title: track.name,
          artist: track.artistName,
          seconds: track.duration,
        ),
      );
    }
    tracks.shuffle();
    return tracks.take(_probeSongs).toList();
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _empty = false;
      _results.clear();
    });
    try {
      final songs = await _sample();
      if (!mounted) return;
      if (songs.isEmpty) {
        setState(() => _empty = true);
        return;
      }
      final probe = _probe ??= StreamProbe();
      for (final song in songs) {
        final result = await probe.run(song);
        if (!mounted) return;
        setState(() => _results.add(result));
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  String _megabytes(int bytes) => (bytes / 1048576).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final full = _results
        .where((r) => r.verdict == StreamProbeVerdict.full)
        .length;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.streamProbeTitle),
          ...settingsSectionSlivers(
            title: l10n.streamProbeTitle,
            children: [
              SettingsItem(
                icon: Icons.play_circle_outline,
                title: _running ? l10n.streamProbeRunning : l10n.streamProbeRun,
                subtitle: _empty
                    ? l10n.streamProbeEmpty
                    : _results.isEmpty
                    ? l10n.streamProbeSubtitle
                    : l10n.streamProbeSummary(full, _results.length),
                onTap: _running ? null : _run,
              ),
            ],
          ),
          if (_results.isNotEmpty)
            ...settingsSectionSlivers(
              title: l10n.streamProbeResults,
              children: [
                for (final result in _results)
                  SettingsItem(
                    icon: result.verdict == StreamProbeVerdict.full
                        ? Icons.check_circle_outline
                        : Icons.error_outline,
                    iconColor: result.verdict == StreamProbeVerdict.full
                        ? colors.primary
                        : colors.error,
                    title: '${result.track.artist} - ${result.track.title}',
                    subtitle: [
                      switch (result.verdict) {
                        StreamProbeVerdict.full => l10n.streamProbeFull,
                        StreamProbeVerdict.wrongLength =>
                          l10n.streamProbeWrongLength,
                        StreamProbeVerdict.truncated =>
                          l10n.streamProbeTruncated,
                        StreamProbeVerdict.noMatch => l10n.streamProbeNoMatch,
                        StreamProbeVerdict.failed => l10n.streamProbeFailed,
                      },
                      if (result.foundTitle != null)
                        l10n.streamProbeFound(
                          result.foundTitle!,
                          '${result.foundSeconds ?? 0}',
                          '${result.track.seconds}',
                        ),
                      if (result.expectedBytes > 0)
                        l10n.streamProbeBytes(
                          _megabytes(result.receivedBytes),
                          _megabytes(result.expectedBytes),
                          result.client ?? '',
                        ),
                      if (result.note != null) result.note!,
                    ].join('\n'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
