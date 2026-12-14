import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

/// How many songs a genre of the tree lists before "Show all songs".
const _songsListed = 8;

/// The Library's genres as a tree: families, their genres and subgenres,
/// each with its songs. A row opens or closes its branch; the arrow at its
/// end opens the songs of the whole branch.
class LibraryGenreTreeSliver extends ConsumerStatefulWidget {
  const LibraryGenreTreeSliver({super.key, required this.onOpen});

  /// Opens a genre's songs: [LibraryBrowseEntry.key] is the key of the songs
  /// to show, the genre's own or those of its whole branch.
  final void Function(LibraryBrowseEntry genre) onOpen;

  @override
  ConsumerState<LibraryGenreTreeSliver> createState() =>
      _LibraryGenreTreeSliverState();
}

class _LibraryGenreTreeSliverState
    extends ConsumerState<LibraryGenreTreeSliver> {
  final _expanded = <String>{};

  LibraryBrowseEntry _entry(String key, String name, int count) =>
      LibraryBrowseEntry(
        source: '',
        key: key,
        name: name,
        artist: '',
        samplePath: '',
        trackCount: count,
      );

  void _toggle(LibraryGenreBranch branch) => setState(() {
    if (!_expanded.remove(branch.key)) _expanded.add(branch.key);
  });

  /// [branch] and what is open under it, one row each, in tree order.
  List<Widget> _rows(LibraryGenreBranch branch, int depth) {
    final open = _expanded.contains(branch.key);
    return [
      _GenreRow(
        key: ValueKey('genre_tree_${branch.key}'),
        branch: branch,
        depth: depth,
        open: open,
        onToggle: () => _toggle(branch),
        onOpen: () => widget.onOpen(
          _entry(branch.songsKey, branch.name, branch.branchCount),
        ),
      ),
      if (open) ...[
        for (final child in branch.children) ..._rows(child, depth + 1),
        if (branch.ownCount > 0)
          _GenreSongs(
            key: ValueKey('genre_tree_songs_${branch.key}'),
            // Songs of a genre with subgenres, none of them sorted into one.
            unsorted: branch.children.isNotEmpty,
            genreKey: branch.key,
            depth: depth + 1,
            total: branch.ownCount,
            onShowAll: () =>
                widget.onOpen(_entry(branch.key, branch.name, branch.ownCount)),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tree = ref.watch(libraryGenreTreeProvider);
    final roots = tree.value?.roots;
    if (roots == null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: tree.hasError
              ? Text(context.l10n.libraryGenresLoadFailed)
              : const AppLoadingIndicator(),
        ),
      );
    }
    if (roots.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              context.l10n.libraryGenresEmpty,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final rows = [for (final root in roots) ..._rows(root, 0)];
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, index) => rows[index],
      ),
    );
  }
}

/// One genre of the tree: an arrow for its branch, its name, its songs and
/// the way to open them.
class _GenreRow extends StatelessWidget {
  const _GenreRow({
    super.key,
    required this.branch,
    required this.depth,
    required this.open,
    required this.onToggle,
    required this.onOpen,
  });

  final LibraryGenreBranch branch;
  final int depth;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final family = depth == 0;
    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: 12.0 + depth * 20),
        child: Row(
          children: [
            AppIcon.adaptive(
              open ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  branch.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (family
                      ? theme.textTheme.titleMedium
                      : theme.textTheme.bodyLarge),
                ),
              ),
            ),
            Text(
              '${branch.branchCount}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            IconButton(
              tooltip: context.l10n.libraryGenreTreeOpen(branch.name),
              icon: AppIcon.adaptive(Icons.arrow_forward_rounded),
              onPressed: onOpen,
            ),
          ],
        ),
      ),
    );
  }
}

/// The songs tagged one genre, as the tree lists them under it. A song
/// plays the genre's songs from there.
class _GenreSongs extends ConsumerWidget {
  const _GenreSongs({
    super.key,
    required this.genreKey,
    required this.depth,
    required this.total,
    required this.onShowAll,
    this.unsorted = false,
  });

  final bool unsorted;
  final String genreKey;
  final int depth;
  final int total;
  final VoidCallback onShowAll;

  PlayableMedia _media(UnifiedLibraryItem item) => item.localItem != null
      ? playableFromLocal(item.localItem!)
      : playableFromHistory(item.historyItem!);

  Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    List<UnifiedLibraryItem> songs,
    int index,
  ) async {
    final playable = [
      for (final song in songs)
        if (song.filePath.trim().isNotEmpty &&
            (song.localItem != null || song.historyItem != null))
          song,
    ];
    final start = playable.indexWhere((song) => song.id == songs[index].id);
    if (start < 0) return;
    try {
      await ref
          .read(playbackProvider.notifier)
          .playMediaQueue(
            playable.map(_media),
            startIndex: start,
            externalPath: playable[start].filePath,
          );
    } catch (error) {
      if (context.mounted) showCannotOpenFileSnackBar(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final songs = ref.watch(libraryGenreSongsProvider(genreKey)).value;
    if (songs == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: AppLoadingIndicator()),
      );
    }
    final start = 12.0 + depth * 20 + 32;
    return Column(
      children: [
        if (unsorted)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: start, top: 8),
              child: Text(
                context.l10n.libraryGenreTreeUnsorted,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        for (final (index, song) in songs.take(_songsListed).indexed)
          InkWell(
            key: ValueKey('genre_tree_song_${song.id}'),
            onTap: () => _play(context, ref, songs, index),
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: start, end: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.trackName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium,
                          ),
                          Text(
                            song.artistName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (total > _songsListed || songs.length > _songsListed)
          InkWell(
            onTap: onShowAll,
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: start, end: 16),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    context.l10n.libraryGenreTreeShowAll,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
