import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/premiumize_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/premiumize_client.dart';
import 'package:mornye/services/premiumize_library_upload.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/settings_group.dart';

/// A song's title from its file name, without the extension or a track
/// number in front.
String premiumizeSongTitle(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
  final title = stem.replaceFirst(RegExp(r'^\d{1,3}\s*[-._)]*\s+'), '').trim();
  return title.isEmpty ? stem : title;
}

/// What the songs of a folder of the uploaded Library play as: the artist is
/// the folder under the Mornye folder and the album the folder itself.
List<PlayableMedia> premiumizeQueue(
  List<PremiumizeEntry> entries,
  List<String> trail,
) {
  final songs = [
    for (final entry in entries)
      if (entry.isAudio && entry.link != null) entry,
  ]..sort((a, b) => a.name.compareTo(b.name));
  final cover = entries.where((entry) => entry.isImage).firstOrNull?.link;
  final album = trail.length > 2 ? trail.last : '';
  final artist = trail.length > 1 ? trail[1] : '';
  return [
    for (final song in songs)
      PlayableMedia(
        id: 'premiumize:${song.id}',
        source: song.link!,
        title: premiumizeSongTitle(song.name),
        artist: artist,
        album: album,
        artUri: cover,
      ),
  ];
}

/// Browses the Library uploaded to the account and plays from it.
class PremiumizeLibraryPage extends ConsumerStatefulWidget {
  const PremiumizeLibraryPage({super.key});

  @override
  ConsumerState<PremiumizeLibraryPage> createState() =>
      _PremiumizeLibraryPageState();
}

class _PremiumizeLibraryPageState extends ConsumerState<PremiumizeLibraryPage> {
  PremiumizeClient? _client;
  final _ids = <String>[];
  final _names = <String>[];
  List<PremiumizeEntry>? _entries;
  Object? _error;
  bool _missingKey = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  Future<void> _start() async {
    final key = await ref.read(premiumizeKeyStoreProvider).read();
    if (!mounted) return;
    if (key == null) {
      setState(() => _missingKey = true);
      return;
    }
    final client = _client = PremiumizeClient(apiKey: key);
    try {
      final root = await client.list();
      if (!mounted) return;
      final library = root
          .where((e) => e.isFolder && e.name == premiumizeLibraryFolder)
          .firstOrNull;
      if (library == null) {
        setState(() => _entries = const []);
        return;
      }
      _ids.add(library.id);
      _names.add(library.name);
      await _load();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _load() async {
    setState(() {
      _entries = null;
      _error = null;
    });
    try {
      final entries = await _client!.list(_ids.last);
      if (mounted) setState(() => _entries = entries);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _open(PremiumizeEntry folder) {
    _ids.add(folder.id);
    _names.add(folder.name);
    return _load();
  }

  Future<void> _up() {
    _ids.removeLast();
    _names.removeLast();
    return _load();
  }

  Future<void> _play(List<PlayableMedia> queue, int index) async {
    if (queue.isEmpty) return;
    await ref
        .read(playbackProvider.notifier)
        .playMediaQueue(
          queue,
          startIndex: index,
          externalPath: queue[index].source,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final entries = _entries;
    final queue = entries == null
        ? const <PlayableMedia>[]
        : premiumizeQueue(entries, _names);
    final folders = [
      for (final entry in entries ?? const <PremiumizeEntry>[])
        if (entry.isFolder) entry,
    ]..sort((a, b) => a.name.compareTo(b.name));
    final status = _missingKey
        ? l10n.premiumizeNeedKey
        : _error != null
        ? l10n.premiumizeCheckFailed(
            _error is PremiumizeException
                ? (_error! as PremiumizeException).message
                : _error.runtimeType.toString(),
          )
        : entries != null && entries.isEmpty && _ids.isEmpty
        ? l10n.premiumizeBrowseEmpty
        : null;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.premiumizeBrowseTitle),
          ...settingsSectionSlivers(
            title: _names.isEmpty ? l10n.premiumizeTitle : _names.join(' / '),
            children: [
              if (status != null)
                SettingsItem(icon: Icons.info_outline, title: status),
              if (_ids.length > 1)
                SettingsItem(
                  icon: Icons.arrow_back,
                  title: l10n.premiumizeBrowseBack,
                  onTap: _up,
                ),
              if (entries == null && status == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              for (final folder in folders)
                SettingsItem(
                  icon: Icons.folder_outlined,
                  title: folder.name,
                  onTap: () => unawaited(_open(folder)),
                ),
              for (var i = 0; i < queue.length; i++)
                SettingsItem(
                  icon: Icons.music_note_outlined,
                  title: queue[i].title,
                  onTap: () => unawaited(_play(queue, i)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
