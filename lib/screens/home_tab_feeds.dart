part of 'home_tab.dart';

/// Home's extension feeds: one shelf for each section that an extension's
/// home feed returned, in the order the extensions are listed.
class _HomeExtensionFeeds extends StatelessWidget {
  const _HomeExtensionFeeds({
    required this.shelves,
    required this.inset,
    required this.shelfInset,
  });

  final List<ExtensionFeedShelf> shelves;

  /// The inset of a section's title.
  final double inset;

  /// The inset of the tiles, which differs from [inset] on Mornye.
  final double shelfInset;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, shelf) in shelves.indexed) ...[
          if (index > 0) const SizedBox(height: 28),
          _HomeSection(
            title: shelf.section.title,
            inset: inset,
            shelf: true,
            child: _HomeExtensionShelf(
              extensionId: shelf.extensionId,
              items: shelf.section.items.take(_homeShelfLimit).toList(),
              inset: shelfInset,
            ),
          ),
        ],
      ],
    );
  }
}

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
          Track(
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
          ),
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
              onTap: () => _open(context, ref, item),
            );
          },
        );
      },
    );
  }
}
