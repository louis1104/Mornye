part of 'home_tab.dart';

/// The switch at the top of Home between Listen, the person's own music, and
/// Discover, the music to find. In Discover it also reads the feeds again.
class _HomeModeSwitch extends ConsumerWidget {
  const _HomeModeSwitch({required this.inset});

  /// The inset of a section's title.
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mode = ref.watch(settingsProvider.select((s) => s.homeLayout.mode));
    final discover = mode == HomeMode.discover;
    // Listen reads no feed state of its own.
    final loading =
        discover &&
        ref.watch(extensionFeedsProvider.select((s) => s.loading.isNotEmpty));
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 8, inset, 4),
      child: Row(
        children: [
          Expanded(
            child: SegmentedButton<HomeMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: HomeMode.listen,
                  label: Text(l10n.homeModeListen),
                  icon: const AppIcon(Icons.headphones_outlined),
                ),
                ButtonSegment(
                  value: HomeMode.discover,
                  label: Text(l10n.homeModeDiscover),
                  icon: const AppIcon(Icons.explore_outlined),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (value) {
                final layout = ref.read(settingsProvider).homeLayout;
                ref
                    .read(settingsProvider.notifier)
                    .setHomeLayout(layout.withMode(value.first));
              },
            ),
          ),
          if (discover) ...[
            const SizedBox(width: 8),
            IconButton(
              icon: const AppIcon(Icons.album_outlined),
              tooltip: l10n.albumWheelOpen,
              onPressed: () =>
                  pushPage<void>(context, (_) => const AlbumWheelScreen()),
            ),
            if (loading)
              const SizedBox.square(
                dimension: 48,
                child: Center(
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else
              IconButton(
                icon: const AppIcon(Icons.refresh),
                tooltip: l10n.homeDiscoverRefresh,
                onPressed: () {
                  ref.read(extensionFeedsProvider.notifier).refresh();
                  ref.invalidate(musicArticlesProvider);
                },
              ),
          ],
        ],
      ),
    );
  }
}

/// Everything under the switch when Discover shows: the Discover sections
/// and the shelves of the extensions' feeds, each in the place the person
/// gave it. [built] holds the sections [_HomeSections] built, of which only
/// the Discover ones are used.
Widget _homeDiscover({
  required BuildContext context,
  required WidgetRef ref,
  required HomeLayout layout,
  required Map<HomeSection, Widget> built,
  required bool offline,
  required double inset,
  required double shelfInset,
  required AppMotionSpec? sliverMotion,
}) {
  final allShelves = ref.watch(extensionFeedShelvesProvider);
  final visibleShelves = ref.watch(homeExtensionFeedsProvider);
  final loading = ref.watch(
    extensionFeedsProvider.select((s) => s.loading.isNotEmpty),
  );
  final slots = layout.discoverSlotsWithReading([
    for (final shelf in allShelves) shelf.slotName,
  ]);
  final widgets = <String, Widget>{
    for (final section in HomeSection.values)
      if (section.isDiscover && built[section] != null)
        section.name: built[section]!,
    // Feeds come from the internet, like the other Discover shelves.
    if (!offline)
      for (final shelf in visibleShelves)
        shelf.slotName: _HomeFeedShelf(
          shelf: shelf,
          inset: inset,
          shelfInset: shelfInset,
        ),
  };
  final places = [
    for (final slot in slots)
      if (widgets[slot] != null) (slot, widgets[slot]!),
  ];

  final Widget? empty = places.isNotEmpty
      ? null
      : loading
      ? const Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: CircularProgressIndicator()),
        )
      : EmptyState(
          icon: Icons.explore_outlined,
          title: context.l10n.homeDiscoverEmptyTitle,
          message: context.l10n.homeDiscoverEmptyMessage,
          action: ExpressiveButton(
            onPressed: () =>
                pushPage<void>(context, (_) => const HomeLayoutPage()),
            icon: const Icon(Icons.tune),
            child: Text(context.l10n.homeEdit),
          ),
        );
  final footer = [?empty, const SizedBox(height: 28), const _HomeEditButton()];

  final motion = sliverMotion;
  if (motion != null) {
    return SliverList.list(
      addSemanticIndexes: false,
      children: [
        _HomeTabState._resizeSection(
          motion,
          key: const ValueKey('home-mode-switch'),
          _HomeModeSwitch(inset: inset),
        ),
        for (final (index, place) in places.indexed)
          _HomeTabState._resizeSection(
            motion,
            key: PageStorageKey(place.$1),
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 12 : 28),
              child: place.$2,
            ),
          ),
        _HomeTabState._resizeSection(
          motion,
          key: const ValueKey('home-discover-footer'),
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: footer,
            ),
          ),
        ),
      ],
    );
  }
  return Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HomeModeSwitch(inset: inset),
        for (final (index, place) in places.indexed) ...[
          SizedBox(height: index == 0 ? 12 : 28),
          place.$2,
        ],
        ...footer,
      ],
    ),
  );
}

/// One shelf of an extension's home feed, with a preview on its songs and
/// albums.
class _HomeFeedShelf extends StatelessWidget {
  const _HomeFeedShelf({
    required this.shelf,
    required this.inset,
    required this.shelfInset,
  });

  final ExtensionFeedShelf shelf;

  /// The inset of the section's title.
  final double inset;

  /// The inset of the tiles, which differs from [inset] on Mornye.
  final double shelfInset;

  @override
  Widget build(BuildContext context) {
    return _HomeSection(
      title: shelf.section.title,
      inset: inset,
      shelf: true,
      child: _HomeExtensionShelf(
        extensionId: shelf.extensionId,
        items: shelf.section.items.take(_homeShelfLimit).toList(),
        inset: shelfInset,
      ),
    );
  }
}

/// The song an item of an extension's feed stands for, from [provider].
Track _trackOfFeedItem(ExploreItem item, String provider) => Track(
  id: item.id,
  name: item.name,
  artistName: item.artists,
  albumName: item.albumName ?? '',
  albumId: item.albumId,
  duration: item.durationMs ~/ 1000,
  releaseDate: item.releaseDate,
  coverUrl: item.coverUrl,
  source: provider,
  explicit: item.explicit,
);

class _HomeExtensionShelf extends ConsumerWidget {
  const _HomeExtensionShelf({
    required this.extensionId,
    required this.items,
    required this.inset,
  });

  final String extensionId;
  final List<ExploreItem> items;
  final double inset;

  /// The extension that owns [item]: the one the item names, else the one
  /// whose feed it came from.
  String _providerOf(ExploreItem item) {
    final named = item.providerId?.trim() ?? '';
    return named.isNotEmpty ? named : extensionId;
  }

  void _open(BuildContext context, WidgetRef ref, ExploreItem item) {
    final provider = _providerOf(item);
    switch (item.type) {
      case 'album':
        navigateToAlbum(
          context,
          albumName: item.name,
          albumId: item.id,
          artistName: item.artists,
          coverUrl: item.coverUrl,
          extensionId: provider,
        );
      case 'playlist':
        pushCardPage<void>(
          context,
          (context) => ExtensionPlaylistScreen(
            extensionId: provider,
            playlistId: item.id,
            playlistName: item.name,
            coverUrl: item.coverUrl,
          ),
        );
      case 'artist':
        pushPage<void>(
          context,
          (context) => ExtensionArtistScreen(
            extensionId: provider,
            artistId: item.id,
            artistName: item.name,
            coverUrl: item.coverUrl,
          ),
        );
      default:
        // A song opens the same options as a song anywhere else: download,
        // preview, add to a playlist, go to its album.
        TrackCollectionQuickActions.showTrackOptionsSheet(
          context,
          ref,
          _trackOfFeedItem(item, provider),
        );
    }
  }

  /// A preview button for songs and albums; null for playlists and artists.
  Widget? _previewOf(ExploreItem item) {
    final provider = _providerOf(item);
    switch (item.type) {
      case 'album':
        return _AlbumPreviewButton(
          extensionId: provider,
          albumId: item.id,
          albumName: item.name,
          artistName: item.artists,
        );
      case 'playlist' || 'artist':
        return null;
      default:
        return PreviewButton(
          track: _trackOfFeedItem(item, provider),
          size: 28,
          dense: isDesktopPlatform,
          overArtwork: true,
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) {
        final rawCacheWidth =
            (coverSize * MediaQuery.devicePixelRatioOf(context)).round();
        final cacheWidth = ((rawCacheWidth + 63) ~/ 64) * 64;
        return _HomeShelf(
          inset: inset,
          coverSize: coverSize,
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            final artists = item.artists.trim();
            return _HomeShelfTile(
              size: coverSize,
              title: item.name,
              subtitle: artists.isNotEmpty ? artists : item.description ?? '',
              semanticLabel: item.name,
              explicit: item.explicit == true,
              cover: PlayerArtwork(
                artUri: item.coverUrl,
                colorScheme: colorScheme,
                cacheWidth: cacheWidth,
                iconSize: 32,
              ),
              coverAction: _previewOf(item),
              onTap: () => _open(context, ref, item),
            );
          },
        );
      },
    );
  }
}

/// A preview button for an album: it reads the album's songs from the
/// extension when pressed, then plays the preview of the first one that has
/// one, as the song buttons do.
class _AlbumPreviewButton extends ConsumerStatefulWidget {
  const _AlbumPreviewButton({
    required this.extensionId,
    required this.albumId,
    required this.albumName,
    required this.artistName,
  });

  final String extensionId;
  final String albumId;
  final String albumName;
  final String artistName;

  @override
  ConsumerState<_AlbumPreviewButton> createState() =>
      _AlbumPreviewButtonState();
}

class _AlbumPreviewButtonState extends ConsumerState<_AlbumPreviewButton> {
  bool _busy = false;
  Track? _song;
  String? _link;

  /// The preview link of one of the album's first songs, or null: from the
  /// extension the album came from, else from any extension that has the
  /// album.
  Future<String?> _find() async {
    try {
      final metadata = await PlatformBridge.getProviderMetadata(
        widget.extensionId,
        'album',
        widget.albumId,
      );
      final songs =
          (metadata['track_list'] ?? metadata['tracks']) as List<dynamic>? ??
          const <dynamic>[];
      for (final entry in songs.take(3)) {
        if (entry is! Map) continue;
        final song = Track.fromBackendMap(
          Map<String, dynamic>.from(entry),
          source: widget.extensionId,
        );
        var link = song.previewUrl?.trim() ?? '';
        if (link.isEmpty) {
          link =
              (await ref.read(previewLinkRefreshProvider)(song))?.trim() ?? '';
        }
        if (link.isNotEmpty) {
          _song = song;
          return link;
        }
      }
    } catch (_) {
      // The extension cannot give the album: search for it by name.
    }
    final album = foldForMatch(widget.albumName);
    final artist = foldForMatch(widget.artistName.split(',').first);
    if (album.isEmpty) return null;
    try {
      final found = await PlatformBridge.searchTracksWithMetadataProviders(
        '${widget.artistName} ${widget.albumName}'.trim(),
        limit: 30,
      );
      for (final result in found) {
        final song = Track.fromBackendMap(result);
        final link = song.previewUrl?.trim() ?? '';
        if (link.isEmpty) continue;
        final sameAlbum = foldForMatch(song.albumName) == album;
        final sameArtist =
            artist.isEmpty || foldForMatch(song.artistName).contains(artist);
        if (sameAlbum && sameArtist) {
          _song = song;
          return link;
        }
      }
    } catch (_) {
      // No extension can search: the public catalogues are next.
    }
    // Last resort: a song of the album from the public catalogues.
    return ref
        .read(publicPreviewFinderProvider)
        .findAlbum(
          album: widget.albumName,
          artist: widget.artistName.split(',').first,
        );
  }

  Future<void> _press() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final unavailable = context.l10n.previewUnavailable;
    var link = _link;
    if (link == null) {
      setState(() => _busy = true);
      try {
        link = await _find();
      } catch (_) {
        link = null;
      }
      if (!mounted) return;
      setState(() => _busy = false);
      if (link == null) {
        messenger.showSnackBar(SnackBar(content: Text(unavailable)));
        return;
      }
      _link = link;
    }
    final song = _song;
    try {
      await ref
          .read(previewPlayerProvider.notifier)
          .toggle(
            link,
            refresh: song == null
                ? null
                : () => ref.read(previewLinkRefreshProvider)(song),
          );
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(unavailable)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final link = _link;
    final playing =
        link != null &&
        ref.watch(
          previewPlayerProvider.select(
            (state) =>
                state.isActiveUrl(link) &&
                state.status == PreviewStatus.playing,
          ),
        );
    return AppIconButton.filled(
      icon: _busy
          ? AppLoadingIndicator(
              size: 20,
              strokeWidth: 2,
              color: colorScheme.onPrimary,
            )
          : Icon(playing ? Icons.pause : Icons.play_arrow),
      tooltip: playing ? context.l10n.previewStop : context.l10n.previewPlay,
      onPressed: _press,
    );
  }
}
